//! The graphics device, made while the first window is not open yet.
//!
//! Loading the graphics driver and handing it the shaders takes longer than anything else about opening the first window, and needs
//! nothing from it. [`prepare`] does it on a thread of its own. Only the clear case is dealt with there, a computer with one graphics
//! chip that has a Vulkan driver. In all others [`WgpuRenderer::new`](crate::WgpuRenderer::new) goes its usual way, with every kind of
//! driver to choose from.
//!
//! When the window is known before it is opened too, [`prepare_window`] has it fitted to the device on that thread as well. Its renderer
//! then does not wait for any of this until there is something to draw.

use crate::{WgpuAtlas, WgpuContext, WgpuRenderer, WgpuSurfaceConfig, pipelines::Shaders, wgpu_renderer::WgpuRendererCore};
use gpui::{AtlasKey, PlatformAtlas as _, RenderImage, RenderImageParams};
use parking_lot::Mutex;
use raw_window_handle::{HasDisplayHandle, HasWindowHandle, RawDisplayHandle, RawWindowHandle};
use std::{
    borrow::Cow,
    sync::{
        Arc,
        mpsc::{Receiver, Sender, channel},
    },
    thread::JoinHandle,
};

pub(crate) struct Early {
    pub context: WgpuContext,
    pub core: WgpuRendererCore,
    pub surface: Option<EarlySurface>,
    /// False when what was painted so far has to be painted again.
    pub atlas_kept: bool,
}

/// The window's surface, ready to be drawn on.
pub(crate) struct EarlySurface {
    pub surface: wgpu::Surface<'static>,
    pub config: wgpu::SurfaceConfiguration,
    pub transparent_alpha_mode: wgpu::CompositeAlphaMode,
    pub opaque_alpha_mode: wgpu::CompositeAlphaMode,
}

/// The device being made.
pub(crate) struct Preparing {
    thread: Option<JoinHandle<Option<Early>>>,
    tell: Option<Sender<Window>>,
    window: Option<RawWindowHandle>,
    pub atlas: Arc<WgpuAtlas>,
    /// What to do when there is no way to draw the window, which shows when its first frame is due.
    pub failed: fn(anyhow::Error) -> !,
}

// Safety: a window's handles are only used while it exists, which whoever calls `prepare_window` sees to.
unsafe impl Send for Preparing {}

struct Window {
    display: RawDisplayHandle,
    window: RawWindowHandle,
    config: WgpuSurfaceConfig,
}

// Safety: as above.
unsafe impl Send for Window {}

/// What nearly every surface asks for. Shaders made for something else than the window turns out to need are made again.
pub(crate) const FORMAT: wgpu::TextureFormat = wgpu::TextureFormat::Bgra8Unorm;
pub(crate) const ALPHA_MODE: wgpu::CompositeAlphaMode = wgpu::CompositeAlphaMode::PreMultiplied;

static PREPARING: Mutex<Option<Preparing>> = Mutex::new(None);

/// Begins to make the device the first window will be drawn with. When that window is one [`prepare_window`] was told about and it turns
/// out that nothing here can draw it, `failed` is called. When there is nothing left to wait for, `done` is.
pub fn prepare(failed: fn(anyhow::Error) -> !, done: impl FnOnce() + Send + 'static) {
    let atlas = Arc::new(WgpuAtlas::without_device());
    let (tell, told) = channel();
    let make = {
        let atlas = Arc::clone(&atlas);
        move || {
            let made = make(&atlas, &told);
            done();
            made
        }
    };
    let thread = std::thread::Builder::new().name("graphics".into()).spawn(make).ok();
    *PREPARING.lock() = thread.is_some().then_some(Preparing { thread, tell: Some(tell), window: None, atlas, failed });
}

/// Tells which window will be the first, before it is opened with [`WgpuRenderer::new`].
///
/// # Safety
/// The window has to stay until its renderer is dropped or, if it never gets one, [`forget_window`] was called.
pub unsafe fn prepare_window<W: HasWindowHandle + HasDisplayHandle>(window: &W, config: WgpuSurfaceConfig) {
    let (Ok(display), Ok(window)) = (window.display_handle(), window.window_handle()) else { return };
    let (display, window) = (display.as_raw(), window.as_raw());
    if let Some(preparing) = PREPARING.lock().as_mut()
        && let Some(tell) = preparing.tell.take()
        && tell.send(Window { display, window, config }).is_ok()
    {
        preparing.window = Some(window);
    }
}

/// Has an image ready for the first frame that shows it. Copying a large one takes a while.
pub fn prepare_image(image: &RenderImage) {
    let atlas = PREPARING.lock().as_ref().map(|preparing| Arc::clone(&preparing.atlas));
    if let (Some(atlas), Some(bytes)) = (atlas, image.as_bytes(0)) {
        let key = AtlasKey::from(RenderImageParams { image_id: image.id, frame_index: 0 });
        let _ = atlas.get_or_insert_with(key, &mut || Ok(Some((image.size(0), Cow::Borrowed(bytes)))));
    }
}

/// The window will not be opened after all.
pub fn forget_window() {
    let preparing = PREPARING.lock().take_if(|preparing| preparing.window.is_some());
    drop(preparing);
}

/// The device [`prepare`] is making, once, for this window. The second value says whether it was told about the window.
pub(crate) fn take(window: RawWindowHandle) -> Option<(Preparing, bool)> {
    let preparing = PREPARING.lock().take()?;
    match preparing.window {
        Some(known) if known != window => None,
        known => Some((preparing, known.is_some())),
    }
}

impl Preparing {
    /// Waits for the device. There is none in all but the clear case.
    pub fn wait(mut self) -> Option<Early> {
        // (what is in the atlas by now can go to the device meanwhile, if there is one)
        self.atlas.before_frame();
        self.join()
    }

    fn join(&mut self) -> Option<Early> {
        // (it may be waiting to be told)
        self.tell = None;
        self.thread.take()?.join().ok().flatten()
    }
}

/// The window goes away next, so nothing may use it any longer.
impl Drop for Preparing {
    fn drop(&mut self) {
        self.join();
    }
}

fn make(atlas: &Arc<WgpuAtlas>, told: &Receiver<Window>) -> Option<Early> {
    if std::env::var_os("GPUI_DEVICE_ID").is_some() {
        return None;
    }
    // (what needs no device can be done until there is one)
    let shaders = std::thread::Builder::new().name("shaders".into()).spawn(|| Shaders::read(false)).ok();
    let instance = wgpu::Instance::new(wgpu::InstanceDescriptor {
        backends: wgpu::Backends::VULKAN,
        // (there are no indirect draws to check)
        flags: wgpu::InstanceFlags::default() - wgpu::InstanceFlags::VALIDATION_INDIRECT_CALL,
        backend_options: wgpu::BackendOptions::default(),
        memory_budget_thresholds: wgpu::MemoryBudgetThresholds::default(),
        display: None,
    });
    let mut adapters = gpui::block_on(instance.enumerate_adapters(wgpu::Backends::VULKAN));
    adapters.retain(|adapter| adapter.get_info().device_type != wgpu::DeviceType::Cpu);
    // With several, it takes the window to tell which one can draw it.
    let adapter = adapters.pop().filter(|_| adapters.is_empty())?;
    let context = gpui::block_on(WgpuContext::for_adapter(instance, adapter)).ok()?;
    let (core, surface, atlas_kept) = std::thread::scope(|scope| {
        let atlas_kept = scope.spawn(|| {
            let kept = atlas.connect(&context);
            atlas.upload_large();
            warm(&context);
            kept
        });
        let core = scope.spawn(|| {
            let shaders = shaders.and_then(|reading| reading.join().ok());
            WgpuRendererCore::new(&context, Arc::clone(atlas), FORMAT, ALPHA_MODE, shaders)
        });
        let surface = told.recv().ok().and_then(|window| fit(&context, window));
        let made = (core.join().ok()?, surface, atlas_kept.join().ok()?);
        // (takes back what is done with, without waiting for it)
        let _ = context.device.poll(wgpu::PollType::Poll);
        Some(made)
    })?;
    Some(Early { context, core, surface, atlas_kept })
}

/// The driver takes its time for the first command buffers. Those of a frame are used again once the device is done with them, so it gets
/// a few that do nothing.
fn warm(context: &WgpuContext) {
    let nothing = context.device.create_buffer(&wgpu::BufferDescriptor {
        label: Some("nothing"),
        size: 4,
        usage: wgpu::BufferUsages::COPY_DST,
        mapped_at_creation: false,
    });
    let commands = [(); 3].map(|()| {
        let mut encoder = context.device.create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
        encoder.clear_buffer(&nothing, 0, None);
        encoder.finish()
    });
    context.queue.submit(commands);
}

fn fit(context: &WgpuContext, window: Window) -> Option<EarlySurface> {
    let Window { display, window, config } = window;
    let target = wgpu::SurfaceTargetUnsafe::RawHandle { raw_display_handle: Some(display), raw_window_handle: window };
    // Safety: whoever told about the window keeps it for as long as this thread runs.
    let surface = unsafe { context.instance.create_surface_unsafe(target) }.ok()?;
    WgpuRenderer::fit_surface(context, surface, &config).inspect_err(|error| log::info!("The window does not fit the prepared device: {error:#}")).ok()
}
