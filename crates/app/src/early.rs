//! Work that needs no window, begun before there is one. Opening a window takes a moment in which the main thread mostly waits for the
//! graphics driver; the applications, their icons and the glass are found and made meanwhile, so the first frame can already show them.
//!
//! [`crate::app`] takes each result once. What is not ready yet it waits for, off the main thread; what does not fit it makes again.

use crate::{
    app::{WINDOW_SIZE, draw_icons},
    assets::Assets,
    glass::{self, Wallpaper},
    prefs::Prefs,
    theme::{Desktop, Glass, SHADOW, WINDOW_RADIUS},
    ui::Picture,
};
use app_terminator_core::{App, env::Env, scan};
use async_channel::{Receiver, bounded};
use gpui::{RenderImage, SvgRenderer};
use std::{collections::HashMap, sync::Arc, thread};

pub struct Early {
    pub desktop: Option<Receiver<Desktop>>,
    pub apps: Option<Receiver<Vec<App>>>,
    /// The icons of those applications.
    pub pictures: Option<Receiver<HashMap<String, Picture>>>,
    /// Nothing comes when there is no wallpaper.
    pub pane: Option<Receiver<Pane>>,
}

/// The glass for a window of this size, its shadow left out.
pub struct Pane {
    pub dark: bool,
    pub size: (u32, u32),
    pub wallpaper: Arc<Wallpaper>,
    pub image: Arc<RenderImage>,
}

impl Early {
    pub fn begin(env: &Env, prefs: &Prefs) -> Self {
        let (env, prefs) = (env.clone(), prefs.clone());
        let (send_apps, apps) = bounded(1);
        let (send_pictures, pictures) = bounded(1);
        thread::spawn(move || {
            let apps = scan::scan(&env);
            let icons: Vec<_> = apps.iter().filter_map(|a| Some((a.key.clone(), a.icon.clone()?))).collect();
            let _ = send_apps.send_blocking(apps);
            let _ = send_pictures.send_blocking(draw_icons(&icons, &SvgRenderer::new(Arc::new(Assets))));
        });
        let (send_desktop, desktop) = bounded(1);
        let (send_pane, pane) = bounded(1);
        thread::spawn(move || {
            let desktop = Desktop::read();
            let dark = prefs.appearance.is_dark(desktop.dark);
            let _ = send_desktop.send_blocking(desktop);
            if prefs.glass == Glass::Frosted
                && let Some(wallpaper) = Wallpaper::load(dark).map(Arc::new)
            {
                let shadow = 2 * f32::from(SHADOW) as u32;
                let size = (WINDOW_SIZE.0 - shadow, WINDOW_SIZE.1 - shadow);
                let image = glass::render(&wallpaper, size.0, size.1, WINDOW_RADIUS.into(), dark);
                let _ = send_pane.send_blocking(Pane { dark, size, wallpaper, image });
            }
        });
        Self { desktop: Some(desktop), apps: Some(apps), pictures: Some(pictures), pane: Some(pane) }
    }
}
