//! Title bars and resize borders, for windows whose program leaves them to the desktop. GNOME does not draw them for Wayland windows.

use crate::server::{InnerServerState, ServerState, SurfaceRole, SurfaceScaleFactor};
use crate::{TitleBars, TitleButton, X11Selection, XConnection};

use ab_glyph::{Font, FontArc, FontVec, Glyph, ScaleFont, VariableFont};
use hecs::{CommandBuffer, Entity, World};
use log::{error, warn};
use smithay_client_toolkit::registry::SimpleGlobal;
use smithay_client_toolkit::shm::slot::SlotPool;
use std::sync::{LazyLock, OnceLock};
use tiny_skia::{Color, ColorU8, FillRule, Paint, PathBuilder, Pixmap, Stroke, Transform};
use wayland_client::Proxy;
use wayland_client::protocol::wl_pointer::{ButtonState, WlPointer};
use wayland_client::protocol::wl_seat::WlSeat;
use wayland_client::protocol::wl_shm;
use wayland_client::protocol::wl_subsurface::WlSubsurface;
use wayland_client::protocol::wl_surface::WlSurface;
use wayland_cursor::CursorTheme;
use wayland_protocols::wp::viewporter::client::wp_viewport::WpViewport;
use wayland_protocols::xdg::decoration::zv1::client::zxdg_toplevel_decoration_v1::ZxdgToplevelDecorationV1;
use wayland_protocols::xdg::shell::client::xdg_toplevel::ResizeEdge;
use xcb::x;

/// How title bars look. Set once, before the first window.
pub static LOOK: OnceLock<TitleBars> = OnceLock::new();

fn look() -> &'static TitleBars {
    LOOK.get_or_init(TitleBars::default)
}

/// How far around the window its edges can be grabbed, and how far from a corner both edges are meant.
const BORDER: i32 = 10;
const CORNER: f64 = 26.0;
const RADIUS: f32 = 10.0;
const BUTTON_WIDTH: f32 = 32.0;
const SIDE_MARGIN: f32 = 4.0;
const TITLE_MARGIN: f32 = 10.0;
/// Milliseconds between the clicks of a double click.
const DOUBLE_CLICK: u32 = 400;

#[derive(Debug)]
pub struct DecorationsData {
    pub wl: Option<ZxdgToplevelDecorationV1>,
    // Boxed to avoid making ToplevelData so much bigger than PopupData
    pub satellite: Option<Box<DecorationsDataSatellite>>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Part {
    Bar,
    Border,
    Cursor,
}

#[derive(Debug, Clone, Copy)]
pub struct DecorationMarker {
    pub parent: Entity,
    pub part: Part,
}

#[derive(Debug)]
struct Piece {
    surface: WlSurface,
    subsurface: WlSubsurface,
    viewport: WpViewport,
    shown: bool,
}

impl Piece {
    fn new(state: &InnerServerState<impl X11Selection>, parent: &WlSurface, part: Part) -> Self {
        let marker = DecorationMarker {
            parent: parent.data().copied().unwrap(),
            part,
        };
        let surface = state.compositor.create_surface(&state.qh, marker);
        let subsurface = state
            .subcompositor
            .get_subsurface(&surface, parent, &state.qh, ());
        let viewport = state.viewporter.get_viewport(&surface, &state.qh, ());
        Self {
            surface,
            subsurface,
            viewport,
            shown: false,
        }
    }

    fn show(&mut self, world: &World, pool: Entity, pixmap: &Pixmap) {
        let mut pool = world.get::<&mut SlotPool>(pool).unwrap();
        let (width, height) = (pixmap.width() as i32, pixmap.height() as i32);
        let (buffer, data) =
            match pool.create_buffer(width, height, width * 4, wl_shm::Format::Argb8888) {
                Ok(b) => b,
                Err(err) => {
                    error!("Failed to create buffer for decorations: {err:?}");
                    return;
                }
            };
        // TODO: support big endian?
        for (data, pixel) in data.chunks_exact_mut(4).zip(pixmap.pixels()) {
            data.copy_from_slice(&[pixel.blue(), pixel.green(), pixel.red(), pixel.alpha()]);
        }
        buffer.attach_to(&self.surface).unwrap();
        self.surface.damage_buffer(0, 0, width, height);
        self.surface.commit();
        self.shown = true;
    }

    fn hide(&mut self) {
        if self.shown {
            self.surface.attach(None, 0, 0);
            self.surface.commit();
            self.shown = false;
        }
    }
}

impl Drop for Piece {
    fn drop(&mut self) {
        self.viewport.destroy();
        self.subsurface.destroy();
        self.surface.destroy();
    }
}

/// What the desktop says about the window, as far as its title bar shows it.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct WindowState {
    pub fullscreen: bool,
    pub maximized: bool,
    pub active: bool,
}

#[derive(Debug)]
pub struct DecorationsDataSatellite {
    pool: Entity,
    bar: Piece,
    border: Piece,
    title: Option<String>,
    state: WindowState,
    /// The window's program does not want another size.
    fixed_size: bool,
    width: i32,
    scale: f32,
    hovered: Option<TitleButton>,
    pressed: Option<TitleButton>,
    last_press: Option<u32>,
}

impl DecorationsDataSatellite {
    pub const TITLEBAR_HEIGHT: i32 = 28;

    pub fn try_new(
        state: &InnerServerState<impl X11Selection>,
        parent: &WlSurface,
        title: Option<&str>,
    ) -> Option<(Box<Self>, Option<CommandBuffer>)> {
        let mut new_pool = None;
        let mut query = state.world.query::<&SlotPool>();
        let pool_entity = if let Some((pool_entity, _)) = query.into_iter().next() {
            pool_entity
        } else {
            new_pool = Some(
                SlotPool::new(1, &SimpleGlobal::from_bound(state.shm.clone()))
                    .inspect_err(|e| {
                        warn!("Couldn't create slot pool for decorations: {e:?}");
                    })
                    .ok()?,
            );
            state.world.reserve_entity()
        };

        let border = Piece::new(state, parent, Part::Border);
        border
            .subsurface
            .set_position(-BORDER, -Self::TITLEBAR_HEIGHT - BORDER);
        border.subsurface.place_below(parent);
        let bar = Piece::new(state, parent, Part::Bar);
        bar.subsurface.set_position(0, -Self::TITLEBAR_HEIGHT);

        Some((
            Self {
                pool: pool_entity,
                bar,
                border,
                title: title.map(str::to_string),
                state: WindowState::default(),
                fixed_size: false,
                width: 0,
                scale: 1.0,
                hovered: None,
                pressed: None,
                last_press: None,
            }
            .into(),
            new_pool.map(|p| {
                let mut buf = CommandBuffer::new();
                buf.insert_one(pool_entity, p);
                buf
            }),
        ))
    }

    #[must_use]
    pub fn will_draw_decorations(&self, width: i32) -> bool {
        width > 0 && !self.state.fullscreen
    }

    pub fn set_state(&mut self, state: WindowState) {
        self.state = state;
    }

    /// Draws everything for a window of this size, to be shown with the window's next picture. Returns the height it takes above it.
    pub fn draw(&mut self, world: &World, (width, height): (i32, i32), scale: f32, fixed_size: bool) -> i32 {
        if !self.will_draw_decorations(width) {
            self.bar.hide();
            self.border.hide();
            return 0;
        }
        (self.width, self.scale, self.fixed_size) = (width, scale, fixed_size);
        self.bar
            .viewport
            .set_destination(width, Self::TITLEBAR_HEIGHT);
        self.bar.show(world, self.pool, &self.bar_pixmap());

        if self.fixed_size || self.state.maximized {
            self.border.hide();
        } else {
            self.border.viewport.set_destination(
                width + 2 * BORDER,
                height + Self::TITLEBAR_HEIGHT + 2 * BORDER,
            );
            // Nothing to see, but it can be grabbed.
            if !self.border.shown {
                self.border
                    .show(world, self.pool, &Pixmap::new(1, 1).unwrap());
            } else {
                self.border.surface.commit();
            }
        }
        Self::TITLEBAR_HEIGHT
    }

    /// Draws the bar again without waiting for the window's next picture.
    fn redraw(&mut self, world: &World) {
        if self.will_draw_decorations(self.width) {
            self.bar.subsurface.set_desync();
            self.bar.show(world, self.pool, &self.bar_pixmap());
            self.bar.subsurface.set_sync();
        }
    }

    pub fn set_title(&mut self, world: &World, title: &str) {
        if self.title.as_deref() != Some(title) {
            self.title = Some(title.to_string());
            self.redraw(world);
        }
    }

    /// The buttons with the middle of each, in the units of the desktop.
    fn buttons(&self) -> Vec<(TitleButton, f32)> {
        let wanted = |b: &&TitleButton| !(self.fixed_size && **b == TitleButton::Maximize);
        let start = SIDE_MARGIN + BUTTON_WIDTH / 2.0;
        let left = look().left.iter().filter(wanted);
        let left = left
            .enumerate()
            .map(move |(i, b)| (*b, start + i as f32 * BUTTON_WIDTH));
        let right: Vec<_> = look().right.iter().filter(wanted).collect();
        let end = self.width as f32 - start;
        let right = right
            .into_iter()
            .rev()
            .enumerate()
            .map(move |(i, b)| (*b, end - i as f32 * BUTTON_WIDTH));
        left.chain(right).collect()
    }

    fn bar_pixmap(&self) -> Pixmap {
        let scale = self.scale;
        let width = (self.width as f32 * scale).round().max(1.0);
        let height = (Self::TITLEBAR_HEIGHT as f32 * scale).round().max(1.0);
        let mut bar = Pixmap::new(width as u32, height as u32).unwrap();
        let (background, ink) = match (look().dark, self.state.active) {
            (true, true) => (Color::from_rgba8(0x30, 0x30, 0x30, 255), 1.0),
            (true, false) => (Color::from_rgba8(0x24, 0x24, 0x24, 255), 0.5),
            (false, true) => (Color::from_rgba8(0xeb, 0xeb, 0xeb, 255), 0.85),
            (false, false) => (Color::from_rgba8(0xfa, 0xfa, 0xfa, 255), 0.45),
        };
        let shade = if look().dark { 1.0 } else { 0.0 };
        let paint = |color: Color| {
            let mut paint = Paint::default();
            paint.set_color(color);
            paint.anti_alias = true;
            paint
        };
        let ink_at = |strength: f32| Color::from_rgba(shade, shade, shade, strength).unwrap();

        // The upper corners are round like those of other windows, unless they are the screen's.
        let radius = if self.state.maximized { 0.0 } else { RADIUS * scale };
        let mut shape = PathBuilder::new();
        shape.move_to(0.0, height);
        shape.line_to(0.0, radius);
        shape.quad_to(0.0, 0.0, radius, 0.0);
        shape.line_to(width - radius, 0.0);
        shape.quad_to(width, 0.0, width, radius);
        shape.line_to(width, height);
        shape.close();
        if let Some(shape) = shape.finish() {
            bar.fill_path(&shape, &paint(background), FillRule::Winding, Transform::identity(), None);
        }

        let (mut from, mut to) = (0.0_f32, width);
        let stroke = Stroke {
            width: (1.25 * scale).max(1.0),
            ..Default::default()
        };
        for (button, middle) in self.buttons() {
            // (whole pixels keep the thin lines sharp)
            let (cx, cy) = ((middle * scale).floor() + 0.5, (height / 2.0).floor() + 0.5);
            let half = BUTTON_WIDTH * scale / 2.0;
            if cx < width / 2.0 { from = from.max(cx + half) } else { to = to.min(cx - half) }
            if self.hovered == Some(button) {
                let strength = if self.pressed == Some(button) { 0.25 } else { 0.12 };
                if let Some(circle) = PathBuilder::from_circle(cx, cy, 11.0 * scale) {
                    bar.fill_path(&circle, &paint(ink_at(strength)), FillRule::Winding, Transform::identity(), None);
                }
            }
            let r = (4.0 * scale).round();
            let mut lines = PathBuilder::new();
            match button {
                TitleButton::Minimize => {
                    lines.move_to(cx - r, cy + r);
                    lines.line_to(cx + r, cy + r);
                }
                TitleButton::Maximize if self.state.maximized => {
                    // One square in front of another.
                    let d = (2.0 * scale).round();
                    lines.move_to(cx - r, cy - r + d);
                    lines.line_to(cx + r - d, cy - r + d);
                    lines.line_to(cx + r - d, cy + r);
                    lines.line_to(cx - r, cy + r);
                    lines.close();
                    lines.move_to(cx - r + d, cy - r);
                    lines.line_to(cx + r, cy - r);
                    lines.line_to(cx + r, cy + r - d);
                }
                TitleButton::Maximize => {
                    lines.move_to(cx - r, cy - r);
                    lines.line_to(cx + r, cy - r);
                    lines.line_to(cx + r, cy + r);
                    lines.line_to(cx - r, cy + r);
                    lines.close();
                }
                TitleButton::Close => {
                    lines.move_to(cx - r, cy - r);
                    lines.line_to(cx + r, cy + r);
                    lines.move_to(cx + r, cy - r);
                    lines.line_to(cx - r, cy + r);
                }
            }
            if let Some(lines) = lines.finish() {
                bar.stroke_path(&lines, &paint(ink_at(ink)), &stroke, Transform::identity(), None);
            }
        }

        let margin = TITLE_MARGIN * scale;
        if let Some(title) = self
            .title
            .as_deref()
            .and_then(|t| title_pixmap(t, to - from - 2.0 * margin, height, scale, (shade, ink)))
        {
            // In the middle of the window where possible, otherwise between the buttons.
            let centred = (width - title.width() as f32) / 2.0;
            let x = centred.clamp(from + margin, (to - margin - title.width() as f32).max(from + margin));
            bar.draw_pixmap(x as i32, 0, title.as_ref(), &Default::default(), Transform::identity(), None);
        }
        bar
    }

    fn button_at(&self, x: f64, y: f64) -> Option<TitleButton> {
        let inside = (0.0..Self::TITLEBAR_HEIGHT as f64).contains(&y);
        let near = |middle: f32| (x - f64::from(middle)).abs() <= f64::from(BUTTON_WIDTH) / 2.0;
        self.buttons().into_iter().find(|(_, middle)| inside && near(*middle)).map(|(button, _)| button)
    }

    fn set_hovered(&mut self, world: &World, hovered: Option<TitleButton>) {
        if self.hovered != hovered {
            self.hovered = hovered;
            self.redraw(world);
        }
    }

    /// Which edges a place on the border stands for.
    fn edge_at(&self, x: f64, y: f64, height: f64) -> ResizeEdge {
        let width = f64::from(self.width + 2 * BORDER);
        let border = f64::from(BORDER);
        let (left, right) = (x < border, x >= width - border);
        let (top, bottom) = (y < border, y >= height - border);
        let (near_left, near_right) = (x < CORNER, x >= width - CORNER);
        let (near_top, near_bottom) = (y < CORNER, y >= height - CORNER);
        if (top && near_left) || (left && near_top) {
            ResizeEdge::TopLeft
        } else if (top && near_right) || (right && near_top) {
            ResizeEdge::TopRight
        } else if (bottom && near_left) || (left && near_bottom) {
            ResizeEdge::BottomLeft
        } else if (bottom && near_right) || (right && near_bottom) {
            ResizeEdge::BottomRight
        } else if top {
            ResizeEdge::Top
        } else if bottom {
            ResizeEdge::Bottom
        } else if left {
            ResizeEdge::Left
        } else if right {
            ResizeEdge::Right
        } else {
            ResizeEdge::None
        }
    }
}

fn title_pixmap(
    title: &str,
    max_width: f32,
    height: f32,
    scale: f32,
    (shade, ink): (f32, f32),
) -> Option<Pixmap> {
    const TEXT_SIZE: f32 = 10.0;
    let font = FONT.as_ref()?;
    let font = font.as_scaled(font.pt_to_px_scale(TEXT_SIZE * scale)?);
    let mut glyphs = Vec::<Glyph>::new();
    let mut end = 0.0;
    let baseline = ((height + font.ascent() + font.descent()) / 2.0).round();
    let dots = font.h_advance(font.glyph_id('…'));
    let mut cut = None;
    for c in title.chars().map(|c| if c.is_control() { ' ' } else { c }) {
        let mut glyph = font.scaled_glyph(c);
        if let Some(previous) = glyphs.last() {
            end += font.kern(previous.id, glyph.id);
        }
        glyph.position = ab_glyph::point(end, baseline);
        end += font.h_advance(glyph.id);
        if end + dots > max_width && cut.is_none() {
            cut = Some(glyphs.len());
        }
        if end > max_width {
            // It does not fit: end it with dots where there is still room for them.
            glyphs.truncate(cut?);
            let last = glyphs.last()?;
            end = last.position.x + font.h_advance(last.id);
            let mut glyph = font.scaled_glyph('…');
            glyph.position = ab_glyph::point(end, baseline);
            end += dots;
            glyphs.push(glyph);
            break;
        }
        glyphs.push(glyph);
    }

    let mut pixmap = Pixmap::new((end.ceil() as u32 + 2).max(1), height as u32)?;
    let (width, height) = (pixmap.width() as i32, pixmap.height() as i32);
    let data = pixmap.pixels_mut();
    let shade = (shade * 255.0) as u8;
    for outline in glyphs.into_iter().filter_map(|g| font.outline_glyph(g)) {
        let bounds = outline.px_bounds();
        outline.draw(|x, y, coverage| {
            let (x, y) = (bounds.min.x as i32 + x as i32, bounds.min.y as i32 + y as i32);
            if (0..width).contains(&x) && (0..height).contains(&y) {
                let alpha = (coverage.min(1.0) * ink * 255.0) as u8;
                let pixel = &mut data[(y * width + x) as usize];
                if alpha > pixel.alpha() {
                    *pixel = ColorU8::from_rgba(shade, shade, shade, alpha).premultiply();
                }
            }
        });
    }
    Some(pixmap)
}

/// The font of the titles. Without one, title bars only have their buttons.
static FONT: LazyLock<Option<FontArc>> = LazyLock::new(|| {
    let (path, index) = look().font.as_ref()?;
    let mut font = FontVec::try_from_vec_and_index(std::fs::read(path).ok()?, *index).ok()?;
    // Many fonts hold all their weights in one file.
    font.set_variation(b"wght", 700.0);
    // (it has to be able to write a title at all)
    (font.glyph_id('a').0 != 0).then(|| FontArc::new(font))
});

/// The pointer over our own parts of a window. (Over the window itself, its program chooses it.)
pub struct DecorationCursor {
    theme: CursorTheme,
    surface: WlSurface,
    viewport: WpViewport,
    scale: f64,
}

/// The serial of the event that brought the pointer to one of our parts, and what it looks like since.
pub struct Entered {
    pub serial: u32,
    pub shown: Option<ResizeEdge>,
}

fn show_cursor<S: X11Selection>(
    state: &mut InnerServerState<S>,
    pointer: Entity,
    parent: Entity,
    edge: ResizeEdge,
) {
    let scale = state
        .world
        .get::<&SurfaceScaleFactor>(parent)
        .map_or(1.0, |s| s.0);
    let serial = match state.world.get::<&mut Entered>(pointer) {
        Ok(mut entered) if entered.shown != Some(edge) => {
            entered.shown = Some(edge);
            entered.serial
        }
        _ => return,
    };
    if state.decoration_cursor.as_ref().is_none_or(|c| c.scale != scale) {
        let (name, size) = look().cursor.clone().unwrap_or_else(|| ("default".into(), 24));
        let pixels = (f64::from(size) * scale).round() as u32;
        let shm = state.shm.clone();
        let Ok(theme) = CursorTheme::load_from_name(&state.client_connection, shm, &name, pixels) else {
            return;
        };
        let marker = DecorationMarker {
            parent: Entity::DANGLING,
            part: Part::Cursor,
        };
        let surface = state.compositor.create_surface(&state.qh, marker);
        let viewport = state.viewporter.get_viewport(&surface, &state.qh, ());
        if let Some(old) = state.decoration_cursor.replace(DecorationCursor {
            theme,
            surface,
            viewport,
            scale,
        }) {
            old.viewport.destroy();
            old.surface.destroy();
        }
    }
    let cursor = state.decoration_cursor.as_mut().unwrap();
    // The names of the CSS standard, then the older ones of X11.
    let names: [&str; 3] = match edge {
        ResizeEdge::Top => ["n-resize", "top_side", "sb_v_double_arrow"],
        ResizeEdge::Bottom => ["s-resize", "bottom_side", "sb_v_double_arrow"],
        ResizeEdge::Left => ["w-resize", "left_side", "sb_h_double_arrow"],
        ResizeEdge::Right => ["e-resize", "right_side", "sb_h_double_arrow"],
        ResizeEdge::TopLeft => ["nw-resize", "top_left_corner", "size_fdiag"],
        ResizeEdge::TopRight => ["ne-resize", "top_right_corner", "size_bdiag"],
        ResizeEdge::BottomLeft => ["sw-resize", "bottom_left_corner", "size_bdiag"],
        ResizeEdge::BottomRight => ["se-resize", "bottom_right_corner", "size_fdiag"],
        _ => ["default", "left_ptr", "arrow"],
    };
    let DecorationCursor { theme, surface, viewport, .. } = cursor;
    for name in names {
        let Some(image) = theme.get_cursor(name).map(|c| &c[0]) else {
            continue;
        };
        let (width, height) = image.dimensions();
        let units = |pixels: u32| f64::from(pixels) / scale;
        viewport.set_destination(units(width).ceil() as i32, units(height).ceil() as i32);
        surface.attach(Some(image), 0, 0);
        surface.damage_buffer(0, 0, i32::MAX, i32::MAX);
        surface.commit();
        let (x, y) = image.hotspot();
        if let Ok(pointer) = state.world.get::<&WlPointer>(pointer) {
            pointer.set_cursor(serial, Some(surface), units(x).round() as i32, units(y).round() as i32);
        }
        return;
    }
}

fn get_decoration(
    world: &World,
    parent: Entity,
) -> Option<hecs::RefMut<'_, Box<DecorationsDataSatellite>>> {
    let role = world.get::<&mut SurfaceRole>(parent).ok()?;
    let has_one = matches!(&*role, SurfaceRole::Toplevel(Some(t)) if t.decoration.satellite.is_some());
    has_one.then(|| {
        hecs::RefMut::map(role, |role| {
            let SurfaceRole::Toplevel(Some(toplevel)) = &mut *role else {
                unreachable!()
            };
            toplevel.decoration.satellite.as_mut().unwrap()
        })
    })
}

fn window_height(world: &World, parent: Entity) -> f64 {
    let Ok(scale) = world.get::<&SurfaceScaleFactor>(parent) else {
        return 0.0;
    };
    let height = world
        .get::<&super::WindowData>(parent)
        .map_or(0, |w| w.attrs.dims.height);
    (f64::from(height) / scale.0).floor()
}

/// The edge under the pointer, if it is on the border.
fn edge(world: &World, marker: DecorationMarker, x: f64, y: f64) -> ResizeEdge {
    if marker.part != Part::Border {
        return ResizeEdge::None;
    }
    let height = window_height(world, marker.parent)
        + f64::from(DecorationsDataSatellite::TITLEBAR_HEIGHT + 2 * BORDER);
    get_decoration(world, marker.parent).map_or(ResizeEdge::None, |d| d.edge_at(x, y, height))
}

pub fn handle_pointer_leave(state: &InnerServerState<impl X11Selection>, marker: DecorationMarker) {
    if let Some(mut decoration) = get_decoration(&state.world, marker.parent) {
        decoration.pressed = None;
        decoration.set_hovered(&state.world, None);
    }
}

/// Where the pointer is on one of our parts.
#[derive(Clone, Copy)]
pub struct PointerPosition(pub f64, pub f64);

pub fn handle_pointer_motion<S: X11Selection>(
    state: &mut InnerServerState<S>,
    pointer: Entity,
    marker: DecorationMarker,
    x: f64,
    y: f64,
) {
    if marker.part == Part::Bar
        && let Some(mut decoration) = get_decoration(&state.world, marker.parent)
    {
        let hovered = decoration.button_at(x, y);
        decoration.set_hovered(&state.world, hovered);
    }
    let _ = state.world.insert_one(pointer, PointerPosition(x, y));
    let edge = edge(&state.world, marker, x, y);
    show_cursor(state, pointer, marker.parent, edge);
}

/// A mouse button, or a finger, at the place last given to [`handle_pointer_motion`].
pub fn handle_pointer_button(
    state: &mut ServerState<impl XConnection>,
    pointer: Entity,
    marker: DecorationMarker,
    seat: &WlSeat,
    serial: u32,
    time: u32,
    button: u32,
    button_state: ButtonState,
) {
    // from linux/input-event-codes.h
    const LEFT: u32 = 0x110;
    const RIGHT: u32 = 0x111;

    let Ok(PointerPosition(x, y)) = state.world.get::<&PointerPosition>(pointer).map(|p| *p) else {
        return;
    };
    let edge = edge(&state.world, marker, x, y);
    let mut close = false;
    {
        let Ok(mut role) = state.world.get::<&mut SurfaceRole>(marker.parent) else {
            return;
        };
        let SurfaceRole::Toplevel(Some(data)) = &mut *role else {
            return;
        };
        let toplevel = data.toplevel.clone();
        let Some(decoration) = data.decoration.satellite.as_mut() else {
            return;
        };
        let toggle_maximized = |decoration: &DecorationsDataSatellite| {
            if decoration.fixed_size {
            } else if decoration.state.maximized {
                toplevel.unset_maximized();
            } else {
                toplevel.set_maximized();
            }
        };
        match (button, button_state) {
            (LEFT, ButtonState::Pressed) if marker.part == Part::Border => {
                if edge != ResizeEdge::None {
                    toplevel.resize(seat, serial, edge);
                }
            }
            (LEFT, ButtonState::Pressed) => {
                let last = decoration.last_press.replace(time);
                decoration.pressed = decoration.button_at(x, y);
                if decoration.pressed.is_some() {
                    decoration.last_press = None;
                    decoration.redraw(&state.world);
                } else if last.is_some_and(|last| time.wrapping_sub(last) < DOUBLE_CLICK) {
                    decoration.last_press = None;
                    toggle_maximized(decoration);
                } else {
                    toplevel._move(seat, serial);
                }
            }
            (LEFT, ButtonState::Released) => {
                let pressed = decoration.pressed.take();
                if pressed.is_some() && pressed == decoration.button_at(x, y) {
                    match pressed.unwrap() {
                        TitleButton::Minimize => toplevel.set_minimized(),
                        TitleButton::Maximize => toggle_maximized(decoration),
                        TitleButton::Close => close = true,
                    }
                }
                decoration.redraw(&state.world);
            }
            (RIGHT, ButtonState::Pressed) if marker.part == Part::Bar => {
                toplevel.show_window_menu(seat, serial, x as i32, y as i32);
            }
            _ => {}
        }
    }
    if close {
        let window = *state.world.get::<&x::Window>(marker.parent).unwrap();
        state.close_x_window(window);
    }
}
