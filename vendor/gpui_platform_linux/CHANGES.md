# Changes to gpui_platform_linux 0.3.0

This is `gpui_platform_linux` 0.3.0 as published on crates.io, from [GPUI](https://github.com/zed-industries/gpui) (commit
`531fd5df2f7fb9c6f8406f885c5254dfa5755ba9`), by Zed Industries and contributors, under the licence next to this file.

- `src/linux/wayland/first.rs` (new): `announce_first_window` says what the first window will be like. Its surface is then asked for
  together with the connection to the display server, instead of when the window is opened, and the renderer is told about it. A window
  that turns out to be different is made the usual way.
- `src/linux/wayland/client.rs`, `src/linux/wayland/window.rs`: hand that surface to the window, with whatever the display server said
  about it so far. The graphics chip of the display server is asked for on a thread.
- A scale that is the same as before does not draw the window again.

Nothing changes for X11.

To see the changes:

    curl -sL https://static.crates.io/crates/gpui_platform_linux/gpui_platform_linux-0.3.0.crate | tar -xz -C /tmp
    diff -r /tmp/gpui_platform_linux-0.3.0/src src
