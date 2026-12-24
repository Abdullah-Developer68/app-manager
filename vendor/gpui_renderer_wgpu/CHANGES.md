# Changes to gpui_renderer_wgpu 0.3.0

This is `gpui_renderer_wgpu` 0.3.0 as published on crates.io, from [GPUI](https://github.com/zed-industries/gpui) (commit
`531fd5df2f7fb9c6f8406f885c5254dfa5755ba9`), by Zed Industries and contributors, under the licence next to this file. The benchmarks are
not here.

What is drawn does not change. When it is prepared does:

- `src/early.rs` (new): `prepare` makes the graphics device on a thread of its own, before there is a window. `prepare_window` tells it
  which window will be the first, so its surface is ready too. `prepare_image` puts an image into the graphics memory ahead of the first
  frame. All of this is for a computer with one graphics chip that has a Vulkan driver; any other goes the usual way.
- `src/pipelines.rs` (new, taken out of `src/wgpu_renderer.rs`): each pipeline is made when it is first used, and its shaders are read
  side by side.
- `src/kept_glyphs.rs` (new): with `keep_glyphs`, letters that were drawn once are used again the next time the program starts, as long as
  the font file, size and position are the same. `unsaved_glyphs` returns what there is to save.
- `src/cosmic_text_system.rs`: the fonts are opened on a thread; `expect_fonts` says which ones will be needed.
- `src/wgpu_atlas.rs`: images can be added while there is no device yet.
- `src/wgpu_renderer.rs`, `src/wgpu_context.rs`: use what was prepared, and wait for it only when there is something to draw.

To see the changes:

    curl -sL https://static.crates.io/crates/gpui_renderer_wgpu/gpui_renderer_wgpu-0.3.0.crate | tar -xz -C /tmp
    diff -r /tmp/gpui_renderer_wgpu-0.3.0/src src
