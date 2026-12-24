//! Work that needs no window, begun before there is one. Opening a window takes a moment in which the main thread mostly waits for the
//! graphics driver; the applications, their icons and the glass are found and made meanwhile, so the first frame can already show them.
//!
//! [`crate::app`] takes each result once. What is not ready yet it waits for, off the main thread; what does not fit it makes again.

use crate::{
    app::WINDOW_SIZE,
    assets::Assets,
    glass::Pane,
    icons,
    prefs::Prefs,
    theme::{Desktop, Glass, SHADOW},
    ui::Picture,
};
use app_manager_core::{App, env::Env, scan};
use async_channel::{Receiver, Sender, bounded};
use gpui::{SharedString, SvgRenderer};
use std::{collections::HashMap, sync::Arc, thread};

pub struct Early {
    pub desktop: Option<Receiver<Desktop>>,
    pub apps: Option<Receiver<Vec<App>>>,
    /// The icons of those applications.
    pub pictures: Option<Receiver<HashMap<String, Picture>>>,
    /// Nothing comes when there is no wallpaper.
    pub pane: Option<Receiver<Pane>>,
}

/// Held by the threads while they have something to find.
pub struct Working(Sender<()>);

/// To wait for them.
#[derive(Clone)]
pub struct Ready(Receiver<()>);

pub fn ready() -> (Working, Ready) {
    let (working, ready) = bounded(1);
    (Working(working), Ready(ready))
}

impl Ready {
    /// Until everything is there, or nothing should wait for it any longer.
    pub async fn wait(self) {
        // (nothing is ever sent: it fails when the last sender is gone, or it was closed)
        let _ = self.0.recv().await;
    }

    pub fn stop_waiting(&self) {
        self.0.close();
    }
}

impl Early {
    pub fn begin(env: &Env, prefs: &Prefs, tell_font: Sender<SharedString>, working: Working) -> Self {
        let (send_apps, apps) = bounded(1);
        let (send_pictures, pictures) = bounded(1);
        let (send_desktop, desktop) = bounded(1);
        let (send_theme, theme) = bounded(1);
        let (send_pane, pane) = bounded(1);
        let (its_env, appearance, glass) = (env.clone(), prefs.appearance, prefs.glass);
        let its_part = working.0.clone();
        thread::spawn(move || {
            let (env, _working) = (its_env, its_part);
            let desktop = Desktop::read(&env);
            let dark = appearance.is_dark(desktop.dark);
            let _ = tell_font.send_blocking(desktop.font.clone());
            let _ = send_theme.send_blocking(desktop.icon_theme.clone());
            let _ = send_desktop.send_blocking(desktop);
            if glass == Glass::Frosted {
                let shadow = 2 * f32::from(SHADOW) as u32;
                if let Some(pane) = Pane::for_opening(&env, dark, (WINDOW_SIZE.0 - shadow, WINDOW_SIZE.1 - shadow)) {
                    gpui_renderer_wgpu::prepare_image(&pane.image);
                    let _ = send_pane.send_blocking(pane);
                }
            }
        });
        let env = env.clone();
        thread::spawn(move || {
            let _working = working;
            let apps = scan::scan_with(&env, || theme.recv_blocking().unwrap_or_default());
            let icons: Vec<_> = apps.iter().filter_map(|a| Some((a.key.clone(), a.icon.clone()?))).collect();
            let _ = send_apps.send_blocking(apps);
            let _ = send_pictures.send_blocking(icons::draw_all(&env, &icons, &SvgRenderer::new(Arc::new(Assets))));
        });
        Self { desktop: Some(desktop), apps: Some(apps), pictures: Some(pictures), pane: Some(pane) }
    }
}
