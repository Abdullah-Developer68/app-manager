//! Colours and measures. `docs/DESIGN.md` says what each is for.

use app_manager_core::{env::Env, scan::settings};
use gpui::{Hsla, Pixels, SharedString, px, rgb};
use serde::{Deserialize, Serialize};

pub const WINDOW_RADIUS: Pixels = px(14.);
pub const PANEL_RADIUS: Pixels = px(12.);
pub const RADIUS: Pixels = px(8.);
pub const SHADOW: Pixels = px(14.);
pub const TOP_BAR: Pixels = px(56.);
pub const TOOLBAR: Pixels = px(46.);
pub const ROW: Pixels = px(42.);
pub const SIDEBAR: Pixels = px(208.);
pub const DETAILS: Pixels = px(272.);

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub enum Appearance {
    #[default]
    System,
    Dark,
    Light,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub enum Glass {
    /// The wallpaper, blurred and lit: looks the same on every desktop.
    #[default]
    Frosted,
    /// The window itself is see-through.
    Clear,
    Solid,
}

#[derive(Clone, Copy)]
pub struct Palette {
    pub dark: bool,
    pub window: Hsla,
    pub content: Hsla,
    pub card: Hsla,
    pub raised: Hsla,
    pub border: Hsla,
    pub divider: Hsla,
    /// The bright top edge of glass things.
    pub shine: Hsla,
    pub text: Hsla,
    pub text_2: Hsla,
    pub text_3: Hsla,
    pub hover: Hsla,
    pub pressed: Hsla,
    pub accent: Hsla,
    /// Text on an accent or danger fill.
    pub on_fill: Hsla,
    pub danger: Hsla,
    pub warn: Hsla,
    pub scrim: Hsla,
}

fn hex(color: u32, alpha: f32) -> Hsla {
    Hsla { a: alpha, ..rgb(color).into() }
}

impl Appearance {
    pub fn is_dark(self, system: bool) -> bool {
        match self {
            Appearance::System => system,
            Appearance::Dark => true,
            Appearance::Light => false,
        }
    }
}

/// What the desktop looks like, read once at start.
#[derive(Clone)]
pub struct Desktop {
    pub font: SharedString,
    /// Whether it is dark. Only for the first frame: the desktop tells the window itself a moment later, and again when it changes.
    pub dark: bool,
    accent: (u32, u32),
    pub icon_theme: String,
}

impl Desktop {
    pub fn read(env: &Env) -> Self {
        let settings = settings(env, "org.gnome.desktop.interface");
        let get = |key: &str| settings.get(key).map_or("", String::as_str);
        let font = get("font-name");
        // `Inter Medium 10`: the size and the weight are not part of the family.
        let words: Vec<&str> = font.split_whitespace().collect();
        let end =
            words.iter().position(|w| w.parse::<f32>().is_ok() || matches!(*w, "Regular" | "Medium" | "Semi-Bold" | "Bold" | "Light")).unwrap_or(words.len());
        let font = words[..end].join(" ");
        // Other desktops may leave this one behind, and say something else to the window.
        let gnome = std::env::var("XDG_CURRENT_DESKTOP").is_ok_and(|d| d.split(':').any(|d| d == "GNOME"));
        let dark = gnome && get("color-scheme") == "prefer-dark";
        Self {
            font: if font.is_empty() { "Inter".into() } else { font.into() },
            dark,
            accent: accent_of(get("gtk-theme")),
            icon_theme: get("icon-theme").into(),
        }
    }
}

/// The accent of a Zorin theme, for dark and for light windows.
fn accent_of(theme: &str) -> (u32, u32) {
    let name = theme.strip_prefix("Zorin").unwrap_or("").split('-').next().unwrap_or("");
    match name {
        "Green" => (0x6FD8A8, 0x147A50),
        "Orange" => (0xFFB46B, 0xA85308),
        "Red" => (0xF5A3B5, 0xA83A58), // rose, so it is not taken for the red of deletion
        "Purple" => (0xC4A5FF, 0x6B3FC4),
        "Grey" => (0xD3D8E0, 0x414853),
        _ => (0x7CC4FF, 0x0A66B5),
    }
}

impl Palette {
    pub fn new(choice: Appearance, glass: Glass, desktop: &Desktop, system_dark: bool) -> Self {
        let dark = choice.is_dark(system_dark);
        let mut p = if dark { Self::dark(desktop.accent.0) } else { Self::light(desktop.accent.1) };
        match glass {
            Glass::Frosted => {}
            // Whatever is behind shows through unblurred on GNOME, so the wash has to do the calming.
            Glass::Clear => p.window.a = 0.84,
            Glass::Solid => p.window.a = 1.0,
        }
        p
    }

    fn dark(accent: u32) -> Self {
        Self {
            dark: true,
            window: hex(0x0E0F11, 0.50),
            content: hex(0x08090A, 0.36),
            card: hex(0x1B1C1F, 0.97),
            raised: hex(0xFFFFFF, 0.055),
            border: hex(0xFFFFFF, 0.09),
            divider: hex(0xFFFFFF, 0.065),
            shine: hex(0xFFFFFF, 0.20),
            text: hex(0xFFFFFF, 0.94),
            text_2: hex(0xFFFFFF, 0.68),
            text_3: hex(0xFFFFFF, 0.50),
            hover: hex(0xFFFFFF, 0.06),
            pressed: hex(0xFFFFFF, 0.10),
            accent: hex(accent, 1.0),
            on_fill: hex(0x0B0B0C, 1.0),
            danger: hex(0xFF6B6B, 1.0),
            warn: hex(0xF2B85A, 1.0),
            scrim: hex(0x000000, 0.52),
        }
    }

    fn light(accent: u32) -> Self {
        Self {
            dark: false,
            window: hex(0xF1F2F4, 0.74),
            content: hex(0xFFFFFF, 0.52),
            card: hex(0xFAFAFB, 0.98),
            raised: hex(0xFFFFFF, 0.70),
            border: hex(0x000000, 0.09),
            divider: hex(0x000000, 0.07),
            shine: hex(0xFFFFFF, 0.90),
            text: hex(0x000000, 0.90),
            text_2: hex(0x000000, 0.64),
            text_3: hex(0x000000, 0.55),
            hover: hex(0x000000, 0.045),
            pressed: hex(0x000000, 0.08),
            accent: hex(accent, 1.0),
            on_fill: hex(0xFFFFFF, 1.0),
            danger: hex(0xC62828, 1.0),
            warn: hex(0x8A5A00, 1.0),
            scrim: hex(0x1A1C20, 0.34),
        }
    }
}
