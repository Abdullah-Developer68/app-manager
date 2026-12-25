# App Manager, in assembly

The same application once more, written by hand in x86-64 assembly: the window, the text, the glass, the list of applications, deleting,
updating, and the display layer that gives one application a scale of its own. There is no compiler and no library, not even that of C. The
programs talk to the kernel, to the display server and to Xwayland themselves.

It stands beside the Rust version in this repository and shares nothing with it: other files, another package, other settings. Both can be
installed at the same time. (On its first start it takes over the look you chose in the other one.)

| | Rust | Assembly |
|---|---|---|
| Opens in | 195 ms | 60 ms |
| Work for the processor until then | 440 ms | 25 ms |
| Memory | 69 MB | 15 MB |
| Package | 11.4 MB | 0.13 MB |
| Installed | 42 MB | 0.5 MB |

Measured on an i5-1235U with Intel graphics, with about 120 applications, from the command to the first picture on the screen, when it had
been opened before.

## Build and install

```sh
sudo apt install binutils                       # `as` and `ld`
assembly/packaging/build-deb.sh                 # writes assembly/dist/app-manager-asm_VERSION_amd64.deb, in about two seconds
sudo apt install ./assembly/dist/app-manager-asm_0.3.0_amd64.deb
```

It is called *App Manager (Assembly)* in the menu, and `app-manager-asm` in a terminal. `sudo apt remove app-manager-asm` takes it away again.

`assembly/build.sh` only builds the three programs, into `assembly/build`:

| Program | Does |
|---|---|
| `app-manager-asm` | The window. |
| `app-manager-asm-helper` | The only part that runs as root, through `pkexec`. Before a removal it asks apt again what would go, and stops if that is not exactly what you agreed to, or if the system needs it. |
| `app-manager-asm-scale` | Starts an application at its own scale, and stays until it closes. |

## What is different

Everything in the [README of the Rust version](../README.md) holds here too, except:

- It needs a Wayland session and an x86-64 processor. There is no way to run the window under X11.
- Screen readers cannot read the window, and it takes no input methods (such as for typing Chinese in the search).
- Letters come from TrueType fonts. If the font of the desktop is of another kind (OpenType with CFF, mostly `.otf`), or if a letter is only in
  such a font, another font is used, or a box is drawn. Fonts that hold all weights in one file are drawn in their regular one.
- Hebrew and Arabic are written from right to left and joined. Indian scripts and others whose letters change their order are not put together.
- Icons that are not PNG are turned into that by the desktop's own `gdk-pixbuf-thumbnailer`, once.
- Drawing tablets are not passed on to applications in the display layer. Nor is explicit synchronisation offered to them, which newer
  desktops use with NVIDIA's own driver.

Some things are better: the window follows a new font, a new wallpaper and a new screen scale while it is open. Menus of old programs in the
display layer open where they belong. What such programs copy can be pasted everywhere. The dates of Flatpaks are right.

Other programs do what is theirs to do, as in the Rust version: `apt`, `dpkg`, `flatpak`, `snapd`, `gio` (Trash), `gdbus`, `gsettings`,
`fc-list`, `pkexec`, `Xwayland`.

## How it is put together

| Files in `src` | Do |
|---|---|
| `sys` `mem` `str` `text` `file` `proc` `json` `env` `kept` | The ground everything stands on: the kernel, memory, strings, files, other programs, and what is kept between starts. |
| `scan` `deb` `installed` `flatpak` `snap` `appimage` `desktop` `icons` `leftovers` | Finding applications, their icons and their data. |
| `plan` `remove` `run` `update` `helper` | Working out what a removal takes along, doing it, and updates. |
| `scale` `command` `runner` `screenscale` `gvariant` | A display scale for one application, or for the screen as long as it is open. |
| `main` `app` `works` `tasks` `actions` | The window at work. |
| `wl` `screen` `pointer` `cursors` `keys` `keysyms` `clip` | The display server: what is shown, and what the user does. |
| `draw` `paths` `png` `font` `fontfind` `rtl` `glass` `pictures` `lucide` | Boxes, curves, pictures, letters and the glass, pixel by pixel. |
| `ui` `theme` `window` `list` `page_…` `details` `dialog` `field` | What the window looks like. |
| `relay` `surface` `seat` `titlebar` `xconn` `xwm` `xlooks` `xclip` | The display layer: it stands between an Xwayland of its own and the desktop, and manages the windows. |
| `test` `shot` | Doing without a window what the window does, for tests. |

## How the code is written

It is Intel syntax for the GNU assembler, for any x86-64 processor (nothing newer than SSE2). A few macros in [`macros.inc`](src/macros.inc)
keep it readable; none of them hides more than some moves and a call.

- **Functions.** `fn NAME, LOCALS` starts one with that many places of eight bytes, `[rbp+v0]`, `[rbp+v1]` and so on; `done` leaves it. `rbx`, `rbp`
  and `r12` to `r15` belong to the caller. `leaf NAME` starts a small one without a frame, which ends with `ret`.
- **Calls.** `inv NAME, A, B, C` puts up to six values where they are expected (`rdi`, `rsi`, `rdx`, `rcx`, `r8`, `r9`) and calls. An empty one
  stays as it is. The comment above a function says what it takes and what it gives back.
- **Yes and no.** A function that answers a question answers with the zero flag, too: `jyes` and `jno` follow the call.
- **Strings** are a place and a length, never a zero at the end. `lit` makes one from a text, `ldstr` and `ststr` load and store one,
  `if_is`, `if_starts`, `if_ends` and `if_has` compare. `sb_begin`, `say_ "…"` and `sb_end` put a new one together.
- **Memory** is taken from one long stretch and not given back piece by piece. Longer work is done by a process of its own, whose memory goes with
  it.
- **Labels** are numbers, with `9:` for the way out where nothing was done.
- **Messages** to the display server are written with `req OBJECT, NUMBER, …` ([`wl.inc`](src/wl.inc)), those to Xwayland with `xr NUMBER, …`
  ([`layer.inc`](src/layer.inc)).

## Tests

```sh
sudo apt install bubblewrap
assembly/test/run.sh
```

This looks through the source for mistakes an assembler does not see, such as an argument that a later one overwrites. Then it installs the
package in a sandbox without a network and with an empty package database of its own, where it lists, scales, updates and deletes made-up
applications. Nothing outside a temporary folder is touched.

`app-manager-asm --list`, `--dump`, `--plan KEY` and `--updates` print what the program finds, without changing anything.
`--draw` draws the window into a file, see [`shot.s`](src/shot.s).

## Licence

[MIT](../LICENSE), except for the display layer (`relay`, `surface`, `seat`, `titlebar`, `xconn`, `xwm`, `xlooks`, `xclip`, `layer.inc`): it follows
the design of [xwayland-satellite](https://github.com/Supreeeme/xwayland-satellite) by Shawn Wallace and contributors, and is under the
[Mozilla Public License 2.0](../vendor/xwayland-satellite/LICENSE) like that. The icons are from [Lucide](https://lucide.dev)
([ISC](../crates/app/assets/icons/LICENSE)).
