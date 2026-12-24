//! What the graphics chip is told about each kind of thing there is to draw.
//!
//! The shaders are one text of WGSL. Reading it takes longer than making all the pipelines from it, and does not need the device, so
//! [`Shaders::read`] can be called before there is one. It also cuts out a small shader for each pipeline: otherwise all of it would be
//! copied, cut and checked again for every one of them.
//!
//! The pipelines nearly every window needs are made side by side in [`Pipelines::new`], the others when something is drawn with them.

use naga::{Module, ShaderStage, compact};
use parking_lot::Mutex;
use std::sync::{Arc, OnceLock};

/// Shader variant for backends with storage buffer support.
pub(crate) const STORAGE_BUFFER_SHADERS: &str = concat!(include_str!("shaders.wgsl"), include_str!("shaders_storage.wgsl"));

/// Shader variant for adapters without storage buffers (WebGL2 and some OpenGL ES drivers).
pub(crate) const WEBGL_SHADERS: &str = concat!(include_str!("shaders.wgsl"), include_str!("shaders_webgl.wgsl"));

/// Subpixel text rendering requires dual-source blending, so it gets its own variants.
pub(crate) const SUBPIXEL_STORAGE_BUFFER_SHADERS: &str = concat!(
    "enable dual_source_blending;\n",
    include_str!("shaders.wgsl"),
    include_str!("shaders_storage.wgsl"),
    include_str!("shaders_subpixel.wgsl"),
);

pub(crate) const SUBPIXEL_WEBGL_SHADERS: &str = concat!(
    "enable dual_source_blending;\n",
    include_str!("shaders.wgsl"),
    include_str!("shaders_webgl.wgsl"),
    include_str!("shaders_subpixel.wgsl"),
);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Kind {
    Quads,
    OpaqueQuads,
    Shadows,
    PathTiles,
    Underlines,
    MonoSprites,
    SubpixelSprites,
    PolySprites,
}

const KINDS: usize = Kind::PolySprites as usize + 1;
/// Those nearly every window needs.
const COMMON: [Kind; 5] = [Kind::Quads, Kind::OpaqueQuads, Kind::Shadows, Kind::MonoSprites, Kind::PolySprites];

impl Kind {
    /// Its name and the entry points of its shaders.
    fn names(self) -> (&'static str, &'static str, &'static str) {
        match self {
            Self::Quads => ("quads", "vs_quad", "fs_quad"),
            Self::OpaqueQuads => ("opaque_quads", "vs_opaque_quad", "fs_opaque_quad"),
            Self::Shadows => ("shadows", "vs_shadow", "fs_shadow"),
            Self::PathTiles => ("path_tiles", "vs_path_tile", "fs_path_tile"),
            Self::Underlines => ("underlines", "vs_underline", "fs_underline"),
            Self::MonoSprites => ("mono_sprites", "vs_mono_sprite", "fs_mono_sprite"),
            Self::SubpixelSprites => ("subpixel_sprites", "vs_mono_sprite", "fs_subpixel_sprite"),
            Self::PolySprites => ("poly_sprites", "vs_poly_sprite", "fs_poly_sprite"),
        }
    }
}

/// The two shaders of a pipeline.
struct Pair {
    vertex: Module,
    fragment: Module,
}

/// The shaders of the common pipelines.
pub(crate) struct Shaders {
    in_textures: bool,
    pairs: [Mutex<Option<Pair>>; COMMON.len()],
}

impl Shaders {
    /// `in_textures` is for devices that cannot read what is to be drawn from a buffer.
    pub fn read(in_textures: bool) -> Self {
        let all = parse(if in_textures { WEBGL_SHADERS } else { STORAGE_BUFFER_SHADERS });
        Self { in_textures, pairs: COMMON.map(|kind| Mutex::new(Some(Pair::cut(&all, kind)))) }
    }

    fn take(&self, kind: Kind) -> Option<Pair> {
        self.pairs[COMMON.iter().position(|common| *common == kind)?].lock().take()
    }
}

impl Pair {
    fn cut(all: &Module, kind: Kind) -> Self {
        let (_, vertex, fragment) = kind.names();
        Self { vertex: cut(all, ShaderStage::Vertex, vertex), fragment: cut(all, ShaderStage::Fragment, fragment) }
    }

    fn read(kind: Kind, in_textures: bool) -> Self {
        let source = match (kind, in_textures) {
            (Kind::SubpixelSprites, true) => SUBPIXEL_WEBGL_SHADERS,
            (Kind::SubpixelSprites, false) => SUBPIXEL_STORAGE_BUFFER_SHADERS,
            (_, true) => WEBGL_SHADERS,
            (_, false) => STORAGE_BUFFER_SHADERS,
        };
        Self::cut(&parse(source), kind)
    }
}

fn parse(source: &str) -> Module {
    // (it is part of the program, and there is a test that reads all of it)
    naga::front::wgsl::parse_str(source).expect("the shaders are valid")
}

/// Just what this entry point needs. Every pipeline would be made from the same otherwise, but wgpu would do this each time.
fn cut(all: &Module, stage: ShaderStage, entry_point: &str) -> Module {
    let mut module = all.clone();
    module.entry_points.retain(|entry| entry.stage == stage && entry.name == entry_point);
    compact::compact(&mut module, compact::KeepUnused::No);
    module
}

#[derive(Clone)]
pub(crate) struct WgpuBindGroupLayouts {
    pub globals: wgpu::BindGroupLayout,
    pub instances: wgpu::BindGroupLayout,
    pub path_tiles: wgpu::BindGroupLayout,
    pub texture: wgpu::BindGroupLayout,
}

pub(crate) struct WgpuPipelines {
    device: Arc<wgpu::Device>,
    layouts: WgpuBindGroupLayouts,
    surface_format: wgpu::TextureFormat,
    pub premultiplied_alpha: bool,
    dual_source_blending: bool,
    in_textures: bool,
    made: [OnceLock<wgpu::RenderPipeline>; KINDS],
}

impl WgpuPipelines {
    pub fn new(
        device: &Arc<wgpu::Device>,
        layouts: &WgpuBindGroupLayouts,
        surface_format: wgpu::TextureFormat,
        alpha_mode: wgpu::CompositeAlphaMode,
        dual_source_blending: bool,
        in_textures: bool,
        shaders: Option<Shaders>,
    ) -> Self {
        // Diagnostic guard: verify the device actually has
        // DUAL_SOURCE_BLENDING. We have a crash report (ZED-5G1) where a
        // feature mismatch caused a wgpu-hal abort, but we haven't
        // identified the code path that produces the mismatch. This
        // guard prevents the crash and logs more evidence.
        // Remove this check once:
        // a) We find and fix the root cause, or
        // b) There are no reports of this warning appearing for some time.
        let device_has_feature = device.features().contains(wgpu::Features::DUAL_SOURCE_BLENDING);
        if dual_source_blending && !device_has_feature {
            log::error!(
                "BUG: dual_source_blending flag is true but device does not \
                 have DUAL_SOURCE_BLENDING enabled (device features: {:?}). \
                 Falling back to mono text rendering. Please report this at \
                 https://github.com/zed-industries/zed/issues",
                device.features(),
            );
        }
        let pipelines = Self {
            device: Arc::clone(device),
            layouts: layouts.clone(),
            surface_format,
            premultiplied_alpha: alpha_mode == wgpu::CompositeAlphaMode::PreMultiplied,
            dual_source_blending: dual_source_blending && device_has_feature,
            in_textures,
            made: std::array::from_fn(|_| OnceLock::new()),
        };
        let shaders = shaders.filter(|shaders| shaders.in_textures == in_textures).unwrap_or_else(|| Shaders::read(in_textures));
        let make = |kind| {
            pipelines.made[kind as usize].get_or_init(|| pipelines.make(kind, shaders.take(kind)));
        };
        #[cfg(target_family = "wasm")]
        COMMON.into_iter().for_each(make);
        #[cfg(not(target_family = "wasm"))]
        std::thread::scope(|scope| {
            let (first, others) = COMMON.split_first().expect("there are some");
            for kind in others {
                scope.spawn(|| make(*kind));
            }
            make(*first);
        });
        pipelines
    }

    /// The pipeline to draw this kind of thing with. Text whose colors are to be blended one by one is drawn like other text on devices
    /// that cannot do that.
    pub fn get(&self, kind: Kind) -> &wgpu::RenderPipeline {
        let kind = if kind == Kind::SubpixelSprites && !self.dual_source_blending { Kind::MonoSprites } else { kind };
        self.made[kind as usize].get_or_init(|| self.make(kind, None))
    }

    fn make(&self, kind: Kind, shaders: Option<Pair>) -> wgpu::RenderPipeline {
        let (name, vertex_entry, fragment_entry) = kind.names();
        let Pair { vertex, fragment } = shaders.unwrap_or_else(|| Pair::read(kind, self.in_textures));
        let module = |module: Module| {
            self.device.create_shader_module(wgpu::ShaderModuleDescriptor {
                label: Some(name),
                source: wgpu::ShaderSource::Naga(std::borrow::Cow::Owned(module)),
            })
        };
        let (vertex, fragment) = (module(vertex), module(fragment));

        let data = if kind == Kind::PathTiles { &self.layouts.path_tiles } else { &self.layouts.instances };
        let mut bind_group_layouts = vec![Some(&self.layouts.globals), Some(data)];
        if matches!(kind, Kind::MonoSprites | Kind::SubpixelSprites | Kind::PolySprites) {
            bind_group_layouts.push(Some(&self.layouts.texture));
        }
        let layout = self.device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some(name),
            bind_group_layouts: &bind_group_layouts,
            immediate_size: 0,
        });

        self.device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some(name),
            layout: Some(&layout),
            vertex: wgpu::VertexState {
                module: &vertex,
                entry_point: Some(vertex_entry),
                buffers: &[],
                compilation_options: wgpu::PipelineCompilationOptions::default(),
            },
            fragment: Some(wgpu::FragmentState {
                module: &fragment,
                entry_point: Some(fragment_entry),
                targets: &[Some(self.target(kind))],
                compilation_options: wgpu::PipelineCompilationOptions::default(),
            }),
            primitive: wgpu::PrimitiveState {
                topology: wgpu::PrimitiveTopology::TriangleStrip,
                strip_index_format: None,
                front_face: wgpu::FrontFace::Ccw,
                cull_mode: None,
                polygon_mode: wgpu::PolygonMode::Fill,
                unclipped_depth: false,
                conservative: false,
            },
            depth_stencil: Some(wgpu::DepthStencilState {
                format: crate::wgpu_renderer::DEPTH_FORMAT,
                depth_write_enabled: Some(kind == Kind::OpaqueQuads),
                depth_compare: Some(wgpu::CompareFunction::Greater),
                stencil: wgpu::StencilState::default(),
                bias: wgpu::DepthBiasState::default(),
            }),
            multisample: wgpu::MultisampleState::default(),
            multiview_mask: None,
            cache: None,
        })
    }

    /// How it is blended with what is there.
    fn target(&self, kind: Kind) -> wgpu::ColorTargetState {
        let blend = match kind {
            Kind::OpaqueQuads => None,
            Kind::SubpixelSprites => Some(wgpu::BlendState {
                color: wgpu::BlendComponent {
                    src_factor: wgpu::BlendFactor::Src1,
                    dst_factor: wgpu::BlendFactor::OneMinusSrc1,
                    operation: wgpu::BlendOperation::Add,
                },
                alpha: wgpu::BlendComponent {
                    src_factor: wgpu::BlendFactor::One,
                    dst_factor: wgpu::BlendFactor::OneMinusSrcAlpha,
                    operation: wgpu::BlendOperation::Add,
                },
            }),
            _ if self.premultiplied_alpha => Some(wgpu::BlendState::PREMULTIPLIED_ALPHA_BLENDING),
            _ => Some(wgpu::BlendState::ALPHA_BLENDING),
        };
        let write_mask = if kind == Kind::SubpixelSprites { wgpu::ColorWrites::COLOR } else { wgpu::ColorWrites::ALL };
        wgpu::ColorTargetState { format: self.surface_format, blend, write_mask }
    }
}
