//! The surface of the first window, asked for as soon as there is a connection.
//!
//! A display server answers a new surface with the scale it is to be drawn at, and only then may anything be shown on it. A program that
//! tells about its first window beforehand ([`announce_first_window`]) has the answer by the time it opens the window: the first frame is
//! drawn at the right scale at once, and the graphics can be fitted to the window meanwhile.

use super::{
    client::{Globals, WaylandClientState, WaylandClientStatePtr, get_window},
    window::{RawWindow, WaylandSurfaceState},
};
use calloop::timer::{TimeoutAction, Timer};
use gpui::{Bounds, Pixels, Size, TitlebarOptions, WindowKind, WindowParams};
use gpui_renderer_wgpu::{WgpuSurfaceConfig, wgpu};
use std::{collections::VecDeque, sync::Mutex};
use wayland_backend::client::ObjectId;
use wayland_client::{Proxy, protocol::wl_surface};
use wayland_protocols::{
    wp::{fractional_scale::v1::client::wp_fractional_scale_v1, viewporter::client::wp_viewport},
    xdg::{
        decoration::zv1::client::zxdg_toplevel_decoration_v1,
        shell::client::{xdg_surface, xdg_toplevel},
    },
};

/// What the first window will be opened with. When it turns out to be opened with something else, this is of no use but does no harm.
#[derive(Clone, Debug)]
pub struct FirstWindow {
    pub title: String,
    pub app_id: String,
    pub size: Size<Pixels>,
    pub min_size: Option<Size<Pixels>>,
    /// Whether it draws its frame and title bar itself.
    pub own_decorations: bool,
}

static ANNOUNCED: Mutex<Option<FirstWindow>> = Mutex::new(None);

/// Tells about the first window, before the program is run. Best done before it has any other thread too: the library that talks to the
/// display server is loaded here, for which the others would have to wait.
pub fn announce_first_window(window: FirstWindow) {
    if std::env::var_os("WAYLAND_DISPLAY").is_some() {
        wayland_sys::client::is_lib_available();
    }
    *ANNOUNCED.lock().unwrap_or_else(|poisoned| poisoned.into_inner()) = Some(window);
}

/// The surface, and what the display server said about it so far.
pub(super) struct FirstSurface {
    window: FirstWindow,
    pub surface: wl_surface::WlSurface,
    pub surface_state: WaylandSurfaceState,
    pub viewport: Option<wp_viewport::WpViewport>,
}

pub(super) enum SurfaceEvent {
    Surface(wl_surface::Event),
    XdgSurface(xdg_surface::Event),
    Toplevel(xdg_toplevel::Event),
    Scale(wp_fractional_scale_v1::Event),
    Decoration(zxdg_toplevel_decoration_v1::Event),
}

/// What was said about the first surface and is not dealt with yet.
pub(super) struct FirstEvents {
    pub surface: ObjectId,
    pub events: VecDeque<SurfaceEvent>,
}

impl FirstSurface {
    /// Asks for the surface of the announced window.
    pub fn new(globals: &Globals) -> Option<Self> {
        let window = ANNOUNCED.lock().ok()?.take()?;
        // (only this protocol tells the scale before the window is shown)
        let scales = globals.fractional_scale_manager.as_ref()?;
        let surface = globals.compositor.create_surface(&globals.qh, ());
        let Ok(surface_state) = WaylandSurfaceState::new(&surface, globals, &params(&window), None, None, None) else {
            surface.destroy();
            return None;
        };
        scales.get_fractional_scale(&surface, &globals.qh, surface.id());
        let viewport = globals.viewporter.as_ref().map(|viewporter| viewporter.get_viewport(&surface, &globals.qh, ()));
        if let Some(toplevel) = surface_state.toplevel() {
            toplevel.set_title(window.title.clone());
            toplevel.set_app_id(window.app_id.clone());
        }
        if let Some(decoration) = surface_state.decoration().filter(|_| window.own_decorations) {
            decoration.set_mode(zxdg_toplevel_decoration_v1::Mode::ClientSide);
        }
        surface.commit();
        Some(Self { window, surface, surface_state, viewport })
    }

    /// Has the graphics fitted to the surface, now that its scale may be known.
    pub fn prepare_graphics(&self, events: &FirstEvents) {
        let scale = events.scale().unwrap_or(1.0);
        let config = WgpuSurfaceConfig {
            size: self.window.size.to_device_pixels(scale),
            transparent: true,
            preferred_present_mode: Some(wgpu::PresentMode::Mailbox),
        };
        // Safety: the surface stays until `forget` or the window it is given to is dropped, whose renderer goes first.
        unsafe { gpui_renderer_wgpu::prepare_window(&RawWindow::new(&self.surface), config) };
    }

    pub fn is_for(&self, params: &WindowParams) -> bool {
        matches!(params.kind, WindowKind::Normal)
            && params.bounds.size == self.window.size
            && params.window_min_size == self.window.min_size
            && params.app_id.as_deref() == Some(self.window.app_id.as_str())
    }

    /// Another window was opened first.
    pub fn forget(mut self) {
        gpui_renderer_wgpu::forget_window();
        if let Some(decoration) = self.surface_state.decoration() {
            decoration.destroy();
        }
        self.surface_state.destroy();
        if let Some(viewport) = &self.viewport {
            viewport.destroy();
        }
        self.surface.destroy();
    }
}

impl FirstEvents {
    pub fn scale(&self) -> Option<f32> {
        self.events.iter().rev().find_map(|event| match event {
            SurfaceEvent::Scale(wp_fractional_scale_v1::Event::PreferredScale { scale }) => Some(*scale as f32 / 120.0),
            _ => None,
        })
    }
}

impl WaylandClientStatePtr {
    /// For the first surface this has to wait for its window, and for everything that was said before.
    pub(super) fn surface_event(&self, surface: &ObjectId, event: SurfaceEvent) {
        let client = self.get_client();
        let mut state = client.borrow_mut();
        match &mut state.first_events {
            Some(first) if first.surface == *surface => first.events.push_back(event),
            _ => {
                drop(state);
                self.handle_surface_event(surface, event);
            }
        }
    }

    fn handle_surface_event(&self, surface: &ObjectId, event: SurfaceEvent) {
        let client = self.get_client();
        let mut state = client.borrow_mut();
        let Some(window) = get_window(&mut state, surface) else { return };
        match event {
            SurfaceEvent::Surface(event) => {
                #[allow(clippy::mutable_key_type)]
                let outputs = state.outputs.clone();
                drop(state);
                window.handle_surface_event(event, outputs);
            }
            SurfaceEvent::XdgSurface(event) => {
                drop(state);
                window.handle_xdg_surface_event(event);
            }
            SurfaceEvent::Toplevel(event) => {
                drop(state);
                if window.handle_toplevel_event(event) {
                    // The close logic will be handled in drop_window()
                    window.close();
                }
            }
            SurfaceEvent::Scale(event) => {
                drop(state);
                window.handle_fractional_scale_event(event);
            }
            SurfaceEvent::Decoration(event) => {
                drop(state);
                window.handle_toplevel_decoration_event(event);
            }
        }
    }

    /// Deals with what was said about the first surface as soon as its window is open, the way it would have been right away.
    pub(super) fn catch_up_soon(&self, state: &WaylandClientState) {
        let this = self.clone();
        let soon = state.loop_handle().insert_source(Timer::immediate(), move |_, _, _| {
            this.catch_up();
            TimeoutAction::Drop
        });
        if let Err(error) = soon {
            log::error!("Failed to follow up on the first window: {error}");
        }
    }

    fn catch_up(&self) {
        while let Some(client) = self.try_get_client() {
            let mut state = client.borrow_mut();
            let Some(first) = &mut state.first_events else { return };
            let Some(event) = first.events.pop_front() else {
                state.first_events = None;
                return;
            };
            let surface = first.surface.clone();
            drop(state);
            self.handle_surface_event(&surface, event);
        }
    }
}

fn params(window: &FirstWindow) -> WindowParams {
    WindowParams {
        bounds: Bounds { origin: Default::default(), size: window.size },
        titlebar: Some(TitlebarOptions { title: Some(window.title.clone().into()), ..Default::default() }),
        kind: WindowKind::Normal,
        is_movable: true,
        app_owns_titlebar_drag: false,
        is_resizable: true,
        is_minimizable: true,
        focus: true,
        show: true,
        icon: None,
        display_id: None,
        app_id: Some(window.app_id.clone()),
        window_min_size: window.min_size,
    }
}
