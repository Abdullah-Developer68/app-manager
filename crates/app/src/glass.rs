//! The window's glass: the wallpaper blurred, bent along the rim and lit from the top left. Made once per window size, off the main thread.

use crate::theme::WINDOW_RADIUS;
use app_manager_core::{
    env::Env,
    kept::{self, State},
    scan::settings,
};
use gpui::{DevicePixels, RenderImage, SvgRenderer, SvgSize};
use image::{Frame, RgbaImage, imageops};
use std::{
    fs::File,
    io::Read,
    path::{Path, PathBuf},
    sync::Arc,
};

/// How far in from the edge the pane is curved, in pixels.
const RIM: f32 = 30.;
/// The wallpaper is worked on at this width: nothing finer survives the blur.
const WORK: u32 = 480;

type Rgb = [f32; 3];

/// The desktop's wallpaper, as small as it is worked on.
pub struct Wallpaper {
    pixels: Vec<[u8; 3]>,
    width: usize,
    height: usize,
}

/// The glass of a window of this size, and what it was made from.
pub struct Pane {
    pub dark: bool,
    pub size: (u32, u32),
    pub wallpaper: Arc<Wallpaper>,
    pub image: Arc<RenderImage>,
}

const KEPT: &str = "glass";

impl Pane {
    /// The glass for a window that opens with this size, or `None` when the desktop has no wallpaper that can be read. It is kept for the
    /// next time, because reading a big wallpaper can take half a second.
    pub fn for_opening(env: &Env, dark: bool, size: (u32, u32)) -> Option<Self> {
        let path = wallpaper_file(env, dark)?;
        let state = State::of([&path]).and(path.to_string_lossy()).and(format!("{dark} {size:?}"));
        kept::open(env, KEPT, &state).and_then(|file| Self::read(file, dark, size)).or_else(|| {
            let wallpaper = Arc::new(Wallpaper::read(&path)?);
            let image = render(&wallpaper, size.0, size.1, WINDOW_RADIUS.into(), dark);
            let sides = [wallpaper.width as u32, wallpaper.height as u32].map(u32::to_le_bytes);
            kept::write(env, KEPT, &state, &[sides.as_flattened(), wallpaper.pixels.as_flattened(), image.as_bytes(0)?]);
            Some(Self { dark, size, wallpaper, image })
        })
    }

    fn read(mut file: File, dark: bool, size: (u32, u32)) -> Option<Self> {
        let mut take = |length: usize| {
            let mut bytes = vec![0; length];
            file.read_exact(&mut bytes).ok().map(|()| bytes)
        };
        let sides = take(8)?;
        let [width, height] = [0, 4].map(|at| u32::from_le_bytes(std::array::from_fn(|i| sides[at + i])) as usize);
        if width > WORK as usize || height > 2 * WORK as usize {
            return None;
        }
        let pixels = take(width * height * 3)?.as_chunks().0.to_vec();
        let image = RgbaImage::from_raw(size.0, size.1, take((size.0 * size.1 * 4) as usize)?)?;
        let wallpaper = Arc::new(Wallpaper { pixels, width, height });
        Some(Self { dark, size, wallpaper, image: Arc::new(RenderImage::new(vec![Frame::new(image)])) })
    }
}

/// Where the wallpaper is.
fn wallpaper_file(env: &Env, dark: bool) -> Option<PathBuf> {
    let settings = settings(env, "org.gnome.desktop.background");
    let get = |key: &str| settings.get(key).filter(|uri| !uri.is_empty());
    let uri = get(if dark { "picture-uri-dark" } else { "picture-uri" }).or_else(|| get("picture-uri"))?;
    Some(PathBuf::from(percent_decode(uri.strip_prefix("file://").unwrap_or(uri))))
}

impl Wallpaper {
    /// The desktop's wallpaper, or `None` when it has none that can be read.
    pub fn load(env: &Env, dark: bool) -> Option<Self> {
        Self::read(&wallpaper_file(env, dark)?)
    }

    fn read(path: &Path) -> Option<Self> {
        let picture = image::ImageReader::open(path).ok()?.with_guessed_format().ok()?.decode().ok()?;
        let height = (WORK * picture.height() / picture.width().max(1)).clamp(1, WORK * 2);
        Some(Self::from_image(&picture.thumbnail_exact(WORK, height).to_rgb8()))
    }

    fn from_image(small: &image::RgbImage) -> Self {
        Self { pixels: small.pixels().map(|p| p.0).collect(), width: small.width() as usize, height: small.height() as usize }
    }

    /// The part of the picture a window of this shape shows, with the picture filling it.
    fn crop(&self, width: f32, height: f32) -> Field {
        let scale = (self.width as f32 / width).min(self.height as f32 / height);
        let (w, h) = (((width * scale) as usize).clamp(1, self.width), ((height * scale) as usize).clamp(1, self.height));
        let (x0, y0) = ((self.width - w) / 2, (self.height - h) / 2);
        let rows = (0..h).flat_map(|y| &self.pixels[(y0 + y) * self.width + x0..][..w]);
        Field { pixels: rows.map(|p| p.map(f32::from)).collect(), width: w, height: h }
    }
}

/// A picture that is being worked on.
struct Field {
    pixels: Vec<Rgb>,
    width: usize,
    height: usize,
}

impl Field {
    /// Three box blurs, which together come close to a Gaussian.
    fn blurred(&self, radius: usize) -> Self {
        let mut out = Self { pixels: self.pixels.clone(), width: self.width, height: self.height };
        let mut line = Vec::new();
        for _ in 0..3 {
            for y in 0..self.height {
                blur_line(&mut out.pixels, y * self.width, 1, self.width, radius, &mut line);
            }
            for x in 0..self.width {
                blur_line(&mut out.pixels, x, self.width, self.height, radius, &mut line);
            }
        }
        out
    }

    /// The colour at `u`, `v` (0 to 1 across the picture), between its pixels.
    fn at(&self, u: f32, v: f32) -> Rgb {
        let x = (u.clamp(0., 1.) * self.width as f32 - 0.5).clamp(0., (self.width - 1) as f32);
        let y = (v.clamp(0., 1.) * self.height as f32 - 0.5).clamp(0., (self.height - 1) as f32);
        let (x0, y0) = (x as usize, y as usize);
        let (x1, y1) = ((x0 + 1).min(self.width - 1), (y0 + 1).min(self.height - 1));
        let (fx, fy) = (x - x0 as f32, y - y0 as f32);
        let p = |x: usize, y: usize| self.pixels[y * self.width + x];
        std::array::from_fn(|c| {
            let top = p(x0, y0)[c] * (1. - fx) + p(x1, y0)[c] * fx;
            let bottom = p(x0, y1)[c] * (1. - fx) + p(x1, y1)[c] * fx;
            top * (1. - fy) + bottom * fy
        })
    }
}

fn blur_line(pixels: &mut [Rgb], start: usize, step: usize, count: usize, radius: usize, line: &mut Vec<Rgb>) {
    line.clear();
    line.extend((0..count).map(|i| pixels[start + i * step]));
    let get = |i: isize| line[i.clamp(0, count as isize - 1) as usize];
    let r = radius as isize;
    let mut sum: Rgb = [0.; 3];
    for i in -r..=r {
        let p = get(i);
        (0..3).for_each(|c| sum[c] += p[c]);
    }
    let n = (2 * radius + 1) as f32;
    for i in 0..count {
        pixels[start + i * step] = sum.map(|s| s / n);
        let (add, drop) = (get(i as isize + r + 1), get(i as isize - r));
        (0..3).for_each(|c| sum[c] += add[c] - drop[c]);
    }
}

/// The glass for a window of `width` by `height` pixels with corners of `radius`.
pub fn render(wallpaper: &Wallpaper, width: u32, height: u32, radius: f32, dark: bool) -> Arc<RenderImage> {
    let (w, h) = (width as f32, height as f32);
    let sharp = wallpaper.crop(w, h);
    // Both in work pixels: about 24 and 6 pixels of an ordinary window. Enough to calm it, not so much that its shapes are lost.
    let deep = sharp.blurred((sharp.width / 46).max(1));
    let shallow = sharp.blurred((sharp.width / 180).max(1));
    let color = |x: u32, y: u32| {
        let (px, py) = (x as f32 + 0.5, y as f32 + 0.5);
        let mut color = deep.at(px / w, py / h).map(|c| calm(c, dark));
        let (depth, nx, ny) = edge(px, py, w, h, radius);
        if depth < RIM {
            let curve = 1. - depth / RIM; // 0 where the pane is flat, 1 at its very edge
            let bend = curve * curve * RIM * 2.6;
            let bent = shallow.at((px - nx * bend) / w, (py - ny * bend) / h);
            // Light falls from the top left; the far corner catches a little of it from inside.
            let facing = (-nx - ny) * std::f32::consts::FRAC_1_SQRT_2;
            let light = curve.powi(7) * (20. + 62. * facing.max(0.) + 26. * (-facing).max(0.));
            let mix = curve.powf(1.3);
            (0..3).for_each(|c| color[c] = color[c] * (1. - mix) + calm(bent[c] * 1.18, dark) * mix + light);
        }
        let grey = color[0] * 0.3 + color[1] * 0.59 + color[2] * 0.11;
        let noise = grain(x, y);
        let [r, g, b] = color.map(|c| (grey + (c - grey) * 1.25 + noise).clamp(0., 255.) as u8);
        [b, g, r, 255] // (GPUI wants blue first)
    };
    let mut out = RgbaImage::new(width, height);
    // Every pixel stands alone, so a few threads take a band of rows each.
    let row = width as usize * 4;
    let band = height.div_ceil(6).max(1);
    std::thread::scope(|s| {
        for (first, rows) in (0..).step_by(band as usize).zip(out.chunks_mut((row * band as usize).max(1))) {
            let color = &color;
            s.spawn(move || {
                for (y, row) in (first..).zip(rows.chunks_exact_mut(row)) {
                    (0..).zip(row.as_chunks_mut().0).for_each(|(x, pixel)| *pixel = color(x, y));
                }
            });
        }
    });
    Arc::new(RenderImage::new(vec![Frame::new(out)]))
}

/// Holds the extremes back so text stays readable on any wallpaper: a white one ends at a mid grey under dark glass, a black one likewise
/// under light glass. What is on the right side already hardly changes.
fn calm(c: f32, dark: bool) -> f32 {
    let limit = |c: f32, most: f32| most * (1. - (-c / most).exp());
    if dark { limit(c, 130.) } else { 255. - limit(255. - c, 110.) }
}

/// How deep inside the rounded window a point lies, and the direction of the nearest edge.
fn edge(x: f32, y: f32, w: f32, h: f32, radius: f32) -> (f32, f32, f32) {
    let (cx, cy) = (x - w / 2., y - h / 2.);
    // (rounder than the window's corners, so the bend flows around them)
    let r = radius.max(RIM).min(w / 2.).min(h / 2.);
    let (qx, qy) = (cx.abs() - (w / 2. - r), cy.abs() - (h / 2. - r));
    if qx > 0. && qy > 0. {
        let len = (qx * qx + qy * qy).sqrt().max(1e-3);
        ((r - len).max(0.), qx / len * cx.signum(), qy / len * cy.signum())
    } else if qx > qy {
        (r - qx, cx.signum(), 0.)
    } else {
        (r - qy, 0., cy.signum())
    }
}

/// From -0.5 to 1.5, without a visible pattern: turns the bands of a dark blur into fine grain.
fn grain(x: u32, y: u32) -> f32 {
    let n = x.wrapping_mul(374_761_393).wrapping_add(y.wrapping_mul(668_265_263));
    let n = (n ^ (n >> 13)).wrapping_mul(1_274_126_177);
    ((n ^ (n >> 16)) & 1023) as f32 / 511.5 - 0.5
}

fn percent_decode(text: &str) -> String {
    let bytes = text.as_bytes();
    let (mut out, mut i) = (Vec::with_capacity(bytes.len()), 0);
    while i < bytes.len() {
        let code = (bytes[i] == b'%').then(|| text.get(i + 1..i + 3)).flatten().and_then(|h| u8::from_str_radix(h, 16).ok());
        out.push(code.unwrap_or(bytes[i]));
        i += if code.is_some() { 3 } else { 1 };
    }
    String::from_utf8_lossy(&out).into_owned()
}

/// An icon file drawn once at the largest size it is shown at, so a list of 1024-pixel pictures does not fill the graphics
/// memory. Files that cannot be read, or that show nothing, give `None`.
pub fn small_icon(path: &Path, size: u32, svg: &SvgRenderer) -> Option<Arc<RenderImage>> {
    if path.extension().is_some_and(|e| e.eq_ignore_ascii_case("svg") || e.eq_ignore_ascii_case("svgz")) {
        let side = DevicePixels(size as i32);
        let drawn = svg.render_parsed(&svg.parse_svg(&std::fs::read(path).ok()?).ok()?, SvgSize::Size(gpui::size(side, side))).ok()?;
        return drawn.as_bytes(0)?.iter().skip(3).step_by(4).any(|alpha| *alpha > 0).then_some(drawn);
    }
    let picture = image::ImageReader::open(path).ok()?.with_guessed_format().ok()?.decode().ok()?;
    let mut picture =
        if picture.width().max(picture.height()) > size { picture.resize(size, size, imageops::FilterType::Triangle) } else { picture }.to_rgba8();
    picture.pixels_mut().for_each(|p| p.0.swap(0, 2));
    Some(Arc::new(RenderImage::new(vec![Frame::new(picture)])))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn plain(color: [u8; 3]) -> Wallpaper {
        Wallpaper::from_image(&image::RgbImage::from_pixel(480, 270, image::Rgb(color)))
    }

    #[test]
    fn a_plain_wallpaper_stays_plain_inside_and_is_lit_at_the_rim() {
        let glass = render(&plain([40, 40, 40]), 300, 200, 14., true);
        let bytes = glass.as_bytes(0).unwrap();
        let at = |x: usize, y: usize| i32::from(bytes[(y * 300 + x) * 4]);
        assert!((at(150, 100) - 34).abs() <= 2, "{}", at(150, 100));
        assert!(at(150, 0) > 60, "the top edge catches the light: {}", at(150, 0));
        assert!(at(150, 0) > at(150, 199), "more than the bottom one");
    }

    #[test]
    fn odd_sizes_do_not_panic() {
        for (w, h) in [(1, 1), (40, 2000), (2000, 40), (61, 59)] {
            render(&plain([200, 10, 90]), w, h, 14., true);
        }
        let dot = Wallpaper::from_image(&image::RgbImage::new(1, 1));
        render(&dot, 50, 50, 14., false);
    }

    #[test]
    fn no_wallpaper_is_too_bright_or_too_dark_for_text() {
        let middle = |color, dark| render(&plain(color), 200, 200, 14., dark).as_bytes(0).unwrap()[(100 * 200 + 100) * 4];
        assert!(middle([255; 3], true) < 120);
        assert!(middle([0; 3], false) > 145);
    }

    #[test]
    fn big_vector_icons_are_drawn_small_and_empty_ones_are_skipped() {
        let dir = std::env::temp_dir().join(format!("app-manager-icons-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let svg = SvgRenderer::new(Arc::new(()));
        let draw = |name: &str, body: &str| {
            let path = dir.join(name);
            std::fs::write(&path, format!(r#"<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024">{body}</svg>"#)).unwrap();
            small_icon(&path, 112, &svg).map(|i| i.size(0).width.0)
        };
        let clipped = r#"<clipPath id="c"><rect width="1024" height="1024"/></clipPath><g clip-path="url(#c)"><circle cx="512" cy="512" r="400"/></g>"#;
        assert_eq!(draw("a.svg", clipped), Some(112));
        assert_eq!(draw("b.SVG", ""), None);
        assert_eq!(draw("c.svg", "<"), None);
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn uris_decode() {
        assert_eq!(percent_decode("/a%20b/%C3%A9%.jpg"), "/a b/é%.jpg");
    }
}
