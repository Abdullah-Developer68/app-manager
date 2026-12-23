<img src="assets/icon.svg" width="72" height="72" alt="">

# App Terminator

See every application installed on your computer, whatever it was installed with, delete the ones you do not want, and give those that
look blurred or too large a display scale of their own.

* Lists Debian packages, Flatpaks, Snaps, AppImages and programs installed by hand, with their size and when they were updated.
* A bin on every row. It asks first, and shows what else would go.
* Two ways to delete: **App only**, or **App and its data**, where you tick which folders go.
* Data, AppImages and hand-installed programs go to the Trash, so they can be brought back.
* Parts of the system have a lock instead of a bin.
* Any application with a window can have [its own display scale](#a-scale-for-one-application).

Written in Rust with [GPUI](https://www.gpui.rs), for Zorin OS and other Ubuntu-based desktops. The look is described in [docs/DESIGN.md](docs/DESIGN.md).

## Install

[Build the package](#build-it), then:

```sh
sudo apt install ./dist/app-terminator_0.2.0_amd64.deb
```

`app-terminator NAME` opens it with the question about that application already on screen. NAME is a package name, a Flatpak ID or the name in the menu.

## A scale for one application

With the screen at 125 %, GNOME draws many programs too small and enlarges the picture, which blurs it, and tells games that the screen has
fewer pixels than it has. Select such an application, pick **100 %** under *Display scale*, and start it again. It gets every pixel of the
screen, and everything else stays at 125 %. The page *Display scale* lists all applications you changed.

There are two ways to do it:

* **Only this app**: the application runs in a small display layer of its own, sharp and at its own scale.
* **Whole screen**: the screen changes its scale while the application is open, and changes back when it closes. For the few applications
  the first way does not suit.

Good to know:

* It counts from the next start, about five seconds after you chose it: GNOME takes that long to notice. Close the application first if it
  is open.
* It belongs to the launcher. An application started from a terminal, or by another application, runs as before.
* Games and others that ignore the desktop's scale can be taken to 100 %, but not made larger. Use *Whole screen* for that.
* A program that can only use Wayland does not start in the layer. Use *Whole screen* for it too.
* Programs in the layer may not be able to record or share the screen, except browsers and what is built on them.
* The layer is for Wayland sessions. *Whole screen* needs GNOME.

## Keys

| Key | Does |
|---|---|
| Up, Down | Move through the list |
| Delete | Ask about the selected application |
| Ctrl+F | Search |
| F5 | Look again |
| Ctrl+, | Settings |
| Esc | Close the dialog, clear the search, go back |

## Build it

[rustup](https://rustup.rs) fetches the right compiler by itself. You also need:

```sh
sudo apt install build-essential dpkg-dev libxkbcommon-dev libxkbcommon-x11-dev libwayland-dev libxcb1-dev libx11-xcb-dev libfontconfig-dev \
  libxcb-cursor-dev libxcb-composite0-dev libxcb-randr0-dev libxcb-res0-dev libxcb-xfixes0-dev libclang-dev
packaging/build-deb.sh   # writes dist/app-terminator_VERSION_ARCH.deb
cargo test --workspace   # deletes nothing outside its own temporary folders
```

## How it is put together

| Part | Does |
|---|---|
| `crates/core` | Finds applications and their data, works out what a removal takes along, carries it out. No window. |
| `crates/app` | The window. |
| `crates/helper` | Installed as `/usr/libexec/app-terminator-helper`. The only part that runs as root, through `pkexec`. It asks apt again what would go, and stops if that is not exactly what you agreed to, or if the system needs it. |
| `crates/scale` | Installed as `/usr/libexec/app-terminator-scale`. Starts an application at its own scale, and stays until it closes. |
| `vendor/xwayland-satellite` | The display layer, with [changes](vendor/xwayland-satellite/CHANGES.md): one application at a fixed scale, each of its pixels one of the screen's, with title bars like those of the desktop. |
| `vendor/cosmic-text` | GPUI's text library with [one change](vendor/cosmic-text/CHANGES.md): it takes the list of installed fonts from the app. |

What makes it open fast:

- The list of installed fonts is kept in `~/.cache/app-terminator/fonts.json` until a font folder changes ([`fonts.rs`](crates/app/src/fonts.rs)). Reading every font file took most of a cold start. The file can be deleted at any time.
- The applications, their icons and the glass are prepared while the graphics are being set up ([`early.rs`](crates/app/src/early.rs)).
- dpkg's and apt's own files are read directly instead of asking `dpkg-query` and `apt-mark`. A test compares the answers. Whatever decides about a removal still asks the commands.

A display scale is kept in the application's launcher and nowhere else: its command is led by `~/.local/share/app-terminator/scaled`. The
launcher of a package is copied to `~/.local/share/applications` for that; the copy follows updates of the original, and goes when you go
back to *As screen* or delete the application. If App Terminator is removed, the launchers start their applications as usual.

Data is matched by name. A folder is ticked for you only if the name is a clear match and no other application uses it. Everything else is shown unticked.

## Licence

[MIT](LICENSE). The icons in the window are from [Lucide](https://lucide.dev) ([ISC](crates/app/assets/icons/LICENSE)), and GPUI is Apache 2.0.
`vendor/cosmic-text` is by Jeremy Soller and contributors ([MIT](vendor/cosmic-text/LICENSE-MIT) or [Apache 2.0](vendor/cosmic-text/LICENSE-APACHE)).
`vendor/xwayland-satellite` is by Shawn Wallace and contributors, and it and the changes to it are under the
[Mozilla Public License 2.0](vendor/xwayland-satellite/LICENSE).
The look was studied from [RustyFiles](https://github.com/gelenmedya/rustyfiles); no code was taken from it.
