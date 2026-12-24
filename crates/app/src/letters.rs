//! The letters that were drawn last time. Drawing them all anew was the largest part of the first frame.

use app_manager_core::{
    env::Env,
    kept::{self, State},
};
use async_channel::{Sender, bounded};
use gpui::{Font, FontWeight, SharedString, font};
use gpui_renderer_wgpu::GlyphKeeper;
use std::{io::Read, path::Path};

const NAME: &str = "letters";

/// To be called before there are any fonts.
pub fn keep() {
    gpui_renderer_wgpu::keep_glyphs(GlyphKeeper { read, state });
}

/// The font of the desktop is told as soon as it is known, and opened then.
pub fn expect() -> Sender<SharedString> {
    let (tell, told) = bounded::<SharedString>(1);
    gpui_renderer_wgpu::expect_fonts(move || {
        let Ok(family) = told.recv_blocking() else { return Vec::new() };
        [FontWeight::NORMAL, FontWeight::MEDIUM, FontWeight::SEMIBOLD].map(|weight| Font { weight, ..font(family.clone()) }).into()
    });
    tell
}

/// Saves them for the next start, if there are new ones.
pub fn save(env: &Env) {
    if let Some(letters) = gpui_renderer_wgpu::unsaved_glyphs() {
        kept::write(env, NAME, &State::default(), &[&letters]);
    }
}

fn read() -> Option<Vec<u8>> {
    let mut letters = Vec::new();
    // (what they depend on is looked at for each font)
    kept::open(&Env::system(), NAME, &State::default())?.read_to_end(&mut letters).ok()?;
    Some(letters)
}

fn state(font: &Path) -> Option<String> {
    let state = State::of([font]);
    state.settled().then(|| state.to_string())
}
