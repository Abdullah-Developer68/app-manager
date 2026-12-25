# Changes to xwayland-satellite 0.8.3

This is [xwayland-satellite](https://github.com/Supreeeme/xwayland-satellite) 0.8.3 (commit `b83eab900644e4c7c77982ce3d44cb490f0c5e1d`),
by Shawn Wallace and contributors, under the Mozilla Public License 2.0 next to this file. The changed files stay under that licence. Its
own program, build script, tests, fonts and optional features (systemd, fontconfig) are not here: `app-manager-scale` uses it as a
library, with one copy running for each app that has its own scale.

**Its own scale for the app**

- `RunData::app_settings`: apps are told a fixed scale, whatever the screen's is, along with any other desktop settings and X resources
  (`lib.rs`, `xstate/settings.rs`, `xstate/xresources.rs`).
- Every pixel of an app is one pixel of the screen. Sizes are rounded the way the compositor does it, and where that leaves a fraction,
  the picture is cropped by up to one pixel instead of being stretched, which would blur it (`server/event.rs`, `server/dispatch.rs`).
- The scale of the screen can be given at the start, so that the first window is right at once.

**Windows that behave like the others on the desktop**

- Title bars, drawn for windows that leave them to the desktop: dark or light, with the desktop's font, buttons in its order, double click,
  the window menu, and edges to resize the window with (`server/decoration.rs`).
- Maximising and minimising, by the app and by the desktop; before, there was only fullscreen (`xstate/mod.rs`, `server/mod.rs`).
- The window manager's name can be given, because some apps only draw their own title bar on desktops they know.
- Windows whose class no launcher knows are given the name of the one the app was started with, for its icon and place in the dock.
- Windows without a title bar can be moved by an app that does it itself, by following the pointer.

**Mistakes in the original**

- When one ended, its Xwayland could start over and connect to the next one that started, which then waited for its own for ever. Xwayland
  is now given its connection instead of the name of a socket, and ends when it is gone (`lib.rs`).
- Events that arrived together with the answer to a request were left lying until something else happened (`XState::events_waiting`).
- An app that does not send or read what is copied can no longer stop all windows; it is given two seconds. Nor does a failed paste end the
  program (`server/selection.rs`, `xstate/selection.rs`).
- After an app set the clipboard in the background, or before it had the keyboard, it no longer got what was copied elsewhere.
- Closing a window that only had marked text lost the clipboard.
- Text copied from older apps, which only offer it as `UTF8_STRING`, could not be pasted into apps of the desktop
  (`xstate/selection.rs`).
- Menus of a window with one of our title bars opened too high by its height, and clicks then met the wrong entry (`server/mod.rs`,
  `server/event.rs`).
- After the scale of the screen changed, a window stayed blurred until its app drew something new (`server/event.rs`).

To see the changes:

    git clone --depth 1 --branch v0.8.3 https://github.com/Supreeeme/xwayland-satellite original
    diff -r original/src src

The tests of the original pass with these changes, once its test compositor knows `set_source`, `set_window_geometry` and `place_below`,
sends window states as 32 bit numbers, and the expected sizes follow the higher title bar (28 instead of 25).
