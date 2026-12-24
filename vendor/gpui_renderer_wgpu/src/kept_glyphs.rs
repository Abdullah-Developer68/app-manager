//! Pictures of glyphs, kept from one run of the program to the next.
//!
//! Drawing a glyph means running the font's own hinting program, which takes about a tenth of a
//! millisecond. A window shows hundreds of different ones, and the first frame needs them all. They
//! come out the same every time for as long as the font file is the same one.

use gpui::{Bounds, DevicePixels, RenderGlyphParams, point, size};
use gpui_util::collections::FxHashMap;
use parking_lot::Mutex;
use std::{ops::Range, path::Path, sync::OnceLock};

/// Where the program keeps them.
pub struct GlyphKeeper {
    /// What [`unsaved_glyphs`] gave in an earlier run, of the same version of the program.
    pub read: fn() -> Option<Vec<u8>>,
    /// Something that is different after a font file has changed in any way. `None` when its
    /// glyphs should not be kept.
    pub state: fn(&Path) -> Option<String>,
}

static KEEPER: OnceLock<GlyphKeeper> = OnceLock::new();
static KEPT: Mutex<Option<Kept>> = Mutex::new(None);

/// To be called before there is a text system. Without it nothing is kept.
pub fn keep_glyphs(keeper: GlyphKeeper) {
    let _ = KEEPER.set(keeper);
}

/// What to keep for the next run, if that is anything new.
pub fn unsaved_glyphs() -> Option<Vec<u8>> {
    KEPT.lock().as_mut()?.unsaved()
}

/// Gets those of the last run ready.
pub(crate) fn load() {
    let Some(keeper) = KEEPER.get() else { return };
    let mut kept = KEPT.lock();
    if kept.is_none() {
        let read = (keeper.read)().and_then(Kept::read);
        *kept = Some(read.unwrap_or_default());
    }
}

/// The number a font file goes by here, if its glyphs are kept.
pub(crate) fn font(file: &Path, face: u32) -> Option<u32> {
    let keeper = KEEPER.get()?;
    KEPT.lock().as_ref()?;
    let state = (keeper.state)(file)?;
    KEPT.lock()
        .as_mut()?
        .font(format!("{face} {state} {}", file.to_str()?))
}

pub(crate) fn bounds(font: Option<u32>, params: &RenderGlyphParams) -> Option<Bounds<DevicePixels>> {
    let key = Key::new(font?, params);
    KEPT.lock().as_mut()?.bounds(&key)
}

/// As [`gpui::PlatformTextSystem::rasterize_glyph`] gives it.
pub(crate) fn picture(font: Option<u32>, params: &RenderGlyphParams) -> Option<Vec<u8>> {
    let key = Key::new(font?, params);
    KEPT.lock().as_ref()?.picture(&key).map(<[u8]>::to_vec)
}

pub(crate) fn add(
    font: Option<u32>,
    params: &RenderGlyphParams,
    bounds: Bounds<DevicePixels>,
    picture: &[u8],
) {
    let Some(font) = font else { return };
    if let Some(kept) = KEPT.lock().as_mut() {
        kept.add(Key::new(font, params), bounds, picture);
    }
}

/// When they take more bytes than this, only those that were shown in this run are kept on.
const PLENTY: usize = 1 << 20;
/// More than this is never kept.
const MOST: usize = 4 << 20;

#[derive(Default)]
struct Kept {
    /// By the number they go by. One that has changed since goes on to be here, and is not asked for
    /// again.
    fonts: Vec<String>,
    glyphs: FxHashMap<Key, Glyph>,
    pictures: Vec<u8>,
    changed: bool,
}

/// All that the picture of a glyph depends on.
#[derive(Clone, Copy, PartialEq, Eq, Hash)]
struct Key {
    font: u32,
    glyph: u32,
    font_size: u32,
    scale_factor: u32,
    variant: [u8; 2],
    is_emoji: bool,
    subpixel_rendering: bool,
}

struct Glyph {
    /// Left, top, width and height.
    bounds: [i32; 4],
    picture: Range<usize>,
    used: bool,
}

impl Key {
    fn new(font: u32, params: &RenderGlyphParams) -> Self {
        Self {
            font,
            glyph: params.glyph_id.0,
            font_size: f32::from(params.font_size).to_bits(),
            scale_factor: params.scale_factor.to_bits(),
            variant: [params.subpixel_variant.x, params.subpixel_variant.y],
            is_emoji: params.is_emoji,
            subpixel_rendering: params.subpixel_rendering,
        }
    }

    /// How many bytes its picture has.
    fn length(&self, [_, _, width, height]: [i32; 4]) -> Option<usize> {
        let pixels = usize::try_from(width)
            .ok()?
            .checked_mul(usize::try_from(height).ok()?)?;
        let bytes = if self.is_emoji || self.subpixel_rendering { 4 } else { 1 };
        pixels.checked_mul(bytes).filter(|length| *length <= MOST)
    }
}

impl Kept {
    fn font(&mut self, font: String) -> Option<u32> {
        // (a line of what is kept)
        if font.contains('\n') {
            return None;
        }
        let known = self.fonts.iter().position(|known| *known == font);
        let number = known.unwrap_or_else(|| {
            self.fonts.push(font);
            self.fonts.len() - 1
        });
        number.try_into().ok()
    }

    fn bounds(&mut self, key: &Key) -> Option<Bounds<DevicePixels>> {
        let glyph = self.glyphs.get_mut(key)?;
        glyph.used = true;
        let [left, top, width, height] = glyph.bounds.map(DevicePixels);
        Some(Bounds {
            origin: point(left, top),
            size: size(width, height),
        })
    }

    fn picture(&self, key: &Key) -> Option<&[u8]> {
        self.pictures.get(self.glyphs.get(key)?.picture.clone())
    }

    fn add(&mut self, key: Key, bounds: Bounds<DevicePixels>, picture: &[u8]) {
        let (at, size) = (bounds.origin, bounds.size);
        let bounds = [at.x.0, at.y.0, size.width.0, size.height.0];
        let start = self.pictures.len();
        if key.length(bounds) != Some(picture.len()) || start + picture.len() > MOST {
            return;
        }
        self.pictures.extend_from_slice(picture);
        let glyph = Glyph {
            bounds,
            picture: start..self.pictures.len(),
            used: true,
        };
        self.glyphs.insert(key, glyph);
        self.changed = true;
    }

    /// The fonts, one to a line and an empty one after them. Then for every glyph its [`Key`] and
    /// bounds, and its picture.
    fn unsaved(&mut self) -> Option<Vec<u8>> {
        if !std::mem::take(&mut self.changed) {
            return None;
        }
        let all = self.pictures.len() <= PLENTY;
        let mut out = Vec::with_capacity(self.pictures.len() + self.glyphs.len() * RECORD);
        for font in &self.fonts {
            out.extend_from_slice(font.as_bytes());
            out.push(b'\n');
        }
        out.push(b'\n');
        for (key, glyph) in &self.glyphs {
            if !all && !glyph.used {
                continue;
            }
            let Some(picture) = self.pictures.get(glyph.picture.clone()) else {
                continue;
            };
            for word in [key.font, key.glyph, key.font_size, key.scale_factor] {
                out.extend_from_slice(&word.to_le_bytes());
            }
            out.extend_from_slice(&key.variant);
            out.extend_from_slice(&[key.is_emoji.into(), key.subpixel_rendering.into()]);
            for number in glyph.bounds {
                out.extend_from_slice(&number.to_le_bytes());
            }
            out.extend_from_slice(picture);
        }
        Some(out)
    }

    fn read(bytes: Vec<u8>) -> Option<Self> {
        let mut kept = Self::default();
        let mut at = 0;
        loop {
            let length = bytes.get(at..)?.iter().position(|byte| *byte == b'\n')?;
            let line = &bytes[at..at + length];
            at += length + 1;
            if line.is_empty() {
                break;
            }
            kept.fonts.push(std::str::from_utf8(line).ok()?.to_owned());
        }
        while at < bytes.len() {
            let (words, _) = bytes.get(at..at + RECORD)?.as_chunks::<4>();
            let word = |ix: usize| u32::from_le_bytes(words[ix]);
            let [x, y, is_emoji, subpixel_rendering] = words[4];
            let key = Key {
                font: word(0),
                glyph: word(1),
                font_size: word(2),
                scale_factor: word(3),
                variant: [x, y],
                is_emoji: is_emoji != 0,
                subpixel_rendering: subpixel_rendering != 0,
            };
            let bounds = [5, 6, 7, 8].map(|ix| i32::from_le_bytes(words[ix]));
            at += RECORD;
            let picture = at..at + key.length(bounds)?;
            at = picture.end;
            bytes.get(picture.clone())?;
            let glyph = Glyph {
                bounds,
                picture,
                used: false,
            };
            kept.glyphs.insert(key, glyph);
        }
        kept.pictures = bytes;
        Some(kept)
    }
}

/// The bytes a glyph has in front of its picture.
const RECORD: usize = 9 * 4;

#[cfg(test)]
mod tests {
    use super::*;
    use gpui::{FontId, GlyphId, px};

    fn params(glyph: u32, subpixel_rendering: bool) -> RenderGlyphParams {
        RenderGlyphParams {
            font_id: FontId(7),
            glyph_id: GlyphId(glyph),
            font_size: px(13.5),
            subpixel_variant: point(1, 0),
            scale_factor: 1.25,
            is_emoji: false,
            subpixel_rendering,
            dilation: 0,
        }
    }

    fn at(left: i32, top: i32, width: i32, height: i32) -> Bounds<DevicePixels> {
        let [left, top, width, height] = [left, top, width, height].map(DevicePixels);
        Bounds {
            origin: point(left, top),
            size: size(width, height),
        }
    }

    #[test]
    fn glyphs_are_the_same_in_the_next_run() {
        let mut first = Kept::default();
        assert!(first.unsaved().is_none(), "there is nothing");
        assert_eq!(first.font("0 a /old.ttf".into()), Some(0));
        let font = first.font("0 a /font.ttf".into()).unwrap();
        let glyphs = [
            (Key::new(font, &params(5, false)), at(-1, -9, 3, 2), vec![1, 2, 3, 4, 5, 6]),
            (Key::new(font, &params(5, true)), at(0, 1, 1, 2), vec![1, 2, 3, 4, 5, 6, 7, 8]),
            (Key::new(font, &params(6, false)), at(0, 0, 0, 0), vec![]),
        ];
        for (key, bounds, picture) in &glyphs {
            first.add(*key, *bounds, picture);
        }
        let bytes = first.unsaved().unwrap();
        assert!(first.unsaved().is_none(), "it has been given out");

        let mut next = Kept::read(bytes).unwrap();
        assert_eq!(next.font("0 b /font.ttf".into()), Some(2), "it has changed");
        assert_eq!(next.font("0 a /font.ttf".into()), Some(font));
        for (key, bounds, picture) in &glyphs {
            assert_eq!(next.bounds(key), Some(*bounds));
            assert_eq!(next.picture(key), Some(picture.as_slice()));
        }
        assert!(next.unsaved().is_none(), "there is nothing new");
        for other in [
            Key::new(2, &params(5, false)),
            Key::new(font, &params(7, false)),
            Key { variant: [2, 0], ..glyphs[0].0 },
            Key { scale_factor: 1f32.to_bits(), ..glyphs[0].0 },
            Key { font_size: 13f32.to_bits(), ..glyphs[0].0 },
        ] {
            assert!(next.bounds(&other).is_none());
        }
        // What is new goes after what there was.
        let new = Key::new(2, &params(9, false));
        next.add(new, at(0, 0, 1, 1), &[9]);
        let mut last = Kept::read(next.unsaved().unwrap()).unwrap();
        assert_eq!(last.picture(&new), Some([9].as_slice()));
        for (key, bounds, picture) in &glyphs {
            assert_eq!(last.bounds(key), Some(*bounds));
            assert_eq!(last.picture(key), Some(picture.as_slice()));
        }
    }

    #[test]
    fn only_what_is_whole_is_used() {
        let mut kept = Kept::default();
        let font = kept.font("font".into()).unwrap();
        assert!(kept.font("two\nlines".into()).is_none());
        let key = Key::new(font, &params(1, false));
        kept.add(key, at(0, 0, 2, 2), &[1, 2, 3]);
        kept.add(key, at(0, 0, -1, -4), &[1, 2, 3, 4]);
        assert!(kept.unsaved().is_none(), "the picture has another size");
        kept.add(key, at(0, 0, 2, 2), &[1, 2, 3, 4]);
        let bytes = kept.unsaved().unwrap();
        let head = "font\n\n".len();
        for length in (0..bytes.len()).filter(|length| *length != head) {
            assert!(Kept::read(bytes[..length].to_vec()).is_none(), "{length}");
        }
        assert!(Kept::read(bytes[..head].to_vec()).unwrap().glyphs.is_empty());
        assert_eq!(Kept::read(bytes).unwrap().glyphs.len(), 1);
    }

    #[test]
    fn they_do_not_grow_forever() {
        let mut kept = Kept::default();
        let picture = vec![1; 1 << 18];
        let key = |glyph| Key::new(0, &params(glyph, false));
        for glyph in 0..100 {
            kept.add(key(glyph), at(0, 0, 512, 512), &picture);
        }
        assert_eq!(kept.pictures.len(), MOST);
        let mut next = Kept::read(kept.unsaved().unwrap()).unwrap();
        assert_eq!(next.glyphs.len(), 16);
        assert!(next.bounds(&key(3)).is_some());
        next.changed = true;
        let mut last = Kept::read(next.unsaved().unwrap()).unwrap();
        assert_eq!(last.glyphs.len(), 1, "the others were not shown");
        last.add(key(50), at(0, 0, 1, 1), &[1]);
        assert_eq!(Kept::read(last.unsaved().unwrap()).unwrap().glyphs.len(), 2);
    }

    /// With the fonts of this computer: what comes out of a file is what is drawn.
    #[cfg(target_os = "linux")]
    #[test]
    fn a_kept_glyph_is_the_one_that_is_drawn() -> anyhow::Result<()> {
        use crate::CosmicTextSystem;
        use gpui::{PlatformTextSystem as _, font};

        keep_glyphs(GlyphKeeper {
            read: || None,
            state: |_| Some("as it is".into()),
        });
        let draw = || -> anyhow::Result<Vec<_>> {
            let fonts = CosmicTextSystem::new("DejaVu Sans");
            let Some(name) = fonts.all_font_names().first().cloned() else {
                return Ok(Vec::new());
            };
            let mut drawn = Vec::new();
            for family in ["DejaVu Sans", "Ubuntu", "Noto Color Emoji", name.as_str()] {
                let Ok(font_id) = fonts.font_id(&font(family.to_owned())) else {
                    continue;
                };
                for (character, size, x) in itertools::iproduct!("Ag 😀".chars(), [12., 13.], 0..2) {
                    let Some(glyph_id) = fonts.glyph_for_char(font_id, character) else {
                        continue;
                    };
                    for (scale_factor, is_emoji, subpixel_rendering) in
                        [(1., false, false), (1.25, false, true), (1.25, family.contains("Emoji"), false)]
                    {
                        let params = RenderGlyphParams {
                            font_id,
                            glyph_id,
                            font_size: px(size),
                            subpixel_variant: point(x, 0),
                            scale_factor,
                            is_emoji,
                            subpixel_rendering,
                            dilation: 0,
                        };
                        let bounds = fonts.glyph_raster_bounds(&params)?;
                        let picture = fonts.rasterize_glyph(&params, bounds).ok();
                        drawn.push((params, bounds, picture));
                    }
                }
            }
            Ok(drawn)
        };
        let drawn = draw()?;
        let bytes = unsaved_glyphs();
        assert_eq!(bytes.is_some(), !drawn.is_empty());
        let Some(bytes) = bytes else { return Ok(()) };
        *KEPT.lock() = Kept::read(bytes);
        let glyphs = KEPT.lock().as_ref().map(|kept| kept.glyphs.len());
        assert!(glyphs.is_some_and(|glyphs| glyphs > 8), "{glyphs:?}");
        assert!(draw()? == drawn, "they look different");
        assert!(unsaved_glyphs().is_none(), "some were drawn again");
        Ok(())
    }
}
