//! The graphics device, made while there is no window yet.
//!
//! Loading the graphics driver and handing it the shaders takes longer than anything else about opening the first window, and none of it
//! needs that window. [`prepare`] does it on a thread of its own; [`WgpuRenderer::new`](crate::WgpuRenderer::new) then only has to fit the
//! result to the window. Only the clear case is dealt with here, a computer with one graphics chip that has a Vulkan driver. In all others
//! `WgpuRenderer::new` goes its usual way, with every kind of driver to choose from.

use crate::{WgpuAtlas, WgpuContext, wgpu_renderer::WgpuRendererCore};
use parking_lot::Mutex;
use std::{sync::Arc, thread::JoinHandle};

pub(crate) struct Early {
    pub context: WgpuContext,
    pub atlas: Arc<WgpuAtlas>,
    pub core: WgpuRendererCore,
}

/// What nearly every surface asks for. Shaders made for something else than the window turns out to need are made again.
pub(crate) const FORMAT: wgpu::TextureFormat = wgpu::TextureFormat::Bgra8Unorm;
pub(crate) const ALPHA_MODE: wgpu::CompositeAlphaMode = wgpu::CompositeAlphaMode::PreMultiplied;

static EARLY: Mutex<Option<JoinHandle<Option<Early>>>> = Mutex::new(None);

/// Begins to make the device the first window will be drawn with.
pub fn prepare() {
    *EARLY.lock() = std::thread::Builder::new().name("graphics".into()).spawn(make).ok();
}

/// The device `prepare` made, once, if it was called and has found one.
pub(crate) fn take() -> Option<Early> {
    let thread = EARLY.lock().take()?;
    thread.join().ok().flatten()
}

fn make() -> Option<Early> {
    if std::env::var_os("GPUI_DEVICE_ID").is_some() {
        return None;
    }
    let instance = wgpu::Instance::new(wgpu::InstanceDescriptor {
        backends: wgpu::Backends::VULKAN,
        flags: wgpu::InstanceFlags::default(),
        backend_options: wgpu::BackendOptions::default(),
        memory_budget_thresholds: wgpu::MemoryBudgetThresholds::default(),
        display: None,
    });
    let mut adapters = gpui::block_on(instance.enumerate_adapters(wgpu::Backends::VULKAN));
    adapters.retain(|adapter| adapter.get_info().device_type != wgpu::DeviceType::Cpu);
    // With several, it takes the window to tell which one can draw it.
    let adapter = adapters.pop().filter(|_| adapters.is_empty())?;
    let context = gpui::block_on(WgpuContext::for_adapter(instance, adapter)).ok()?;
    let atlas = Arc::new(WgpuAtlas::from_context(&context));
    let core = WgpuRendererCore::new(&context, atlas.clone(), FORMAT, ALPHA_MODE);
    Some(Early { context, atlas, core })
}
