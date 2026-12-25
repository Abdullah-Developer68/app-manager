<img src="assets/icon.svg" width="72" height="72" alt="">

# App Manager

See every application installed on your computer, whatever it was installed with, keep them up to date, delete the ones you do not want,
and give those that look blurred or too large a display scale of their own.

* Lists Debian packages, Flatpaks, Snaps, AppImages and programs installed by hand, with their size and when they were updated.
* [Updates](#updates) for a single application, or for everything on the computer at once.
* A bin on every row. It asks first, and shows what else would go.
* Two ways to delete: **App only**, or **App and its data**, where you tick which folders go.
* Data, AppImages and hand-installed programs go to the Trash, so they can be brought back.
* Parts of the system have a lock instead of a bin.
* Any application with a window can have [its own display scale](#a-scale-for-one-application).

Written in Rust with [GPUI](https://www.gpui.rs), for Zorin OS and other Ubuntu-based desktops. The look is described in [docs/DESIGN.md](docs/DESIGN.md).

## Install

[Build the package](#build-it), then:

```sh
sudo apt install ./dist/app-manager_0.3.1_amd64.deb
```

It was called App Terminator until version 0.2.0. The new package replaces the old one, and your settings and display scales come along.

`app-manager NAME` opens it with the question about that application already on screen. NAME is a package name, a Flatpak ID or the name in the menu.

## Updates

The page *Updates* lists every application that has a newer version, with an **Update** button on each row. Below them are the parts of
the system and what applications share; those come with **Update everything**. In the other lists, an arrow marks what can be updated.

* It looks by itself shortly after it opens, at most every three hours. *Look again* also fetches new package lists first.
* Debian packages and snaps ask for your password, once for all of them. Flatpaks need none.
* Downloading can be stopped. Installing cannot, and goes on to its end if you close the window meanwhile.
* No update removes a package. What would need that is held back, and so is what Ubuntu is still handing out in steps.
* Settings files of the system that you changed stay as they are.
* A Debian package that came from a downloaded file has no source to update from, and neither has one whose source was switched off, as
  system upgrades do with those of others. The details of the application say so. Nor does anybody keep count of AppImages and what was
  installed by hand. Get those from their website.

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
| F5 | Look again. On the page *Updates*: look for updates |
| Ctrl+, | Settings |
| Esc | Close the dialog, clear the search, go back |

## Build it

[rustup](https://rustup.rs) fetches the right compiler by itself. You also need:

```sh
sudo apt install build-essential dpkg-dev libxkbcommon-dev libxkbcommon-x11-dev libwayland-dev libxcb1-dev libx11-xcb-dev libfontconfig-dev \
  libxcb-cursor-dev libxcb-composite0-dev libxcb-randr0-dev libxcb-res0-dev libxcb-xfixes0-dev libclang-dev
packaging/build-deb.sh   # writes dist/app-manager_VERSION_ARCH.deb
cargo test --workspace   # deletes nothing outside its own temporary folders
```

## How it is put together

| Part | Does |
|---|---|
| `crates/core` | Finds applications, their data and their updates, works out what a removal takes along, carries it out. No window. |
| `crates/app` | The window. |
| `crates/helper` | Installed as `/usr/libexec/app-manager-helper`. The only part that runs as root, through `pkexec`. Before a removal it asks apt again what would go, and stops if that is not exactly what you agreed to, or if the system needs it. It also installs updates of packages and snaps, and fetches package lists. |
| `crates/scale` | Installed as `/usr/libexec/app-manager-scale`. Starts an application at its own scale, and stays until it closes. |
| `vendor/xwayland-satellite` | The display layer, with [changes](vendor/xwayland-satellite/CHANGES.md): one application at a fixed scale, each of its pixels one of the screen's, with title bars like those of the desktop. |
| `vendor/cosmic-text` | GPUI's text library, with [changes](vendor/cosmic-text/CHANGES.md): it takes the list of installed fonts from the app. |
| `vendor/gpui_renderer_wgpu` | GPUI's renderer, with [changes](vendor/gpui_renderer_wgpu/CHANGES.md): it gets the graphics ready while there is no window yet, and keeps the letters it drew. |
| `vendor/gpui_platform_linux` | GPUI's Linux layer, with [changes](vendor/gpui_platform_linux/CHANGES.md): it asks for the first window before the app opens it. |

What makes it open fast:

- What was found last time is kept in `~/.cache/app-manager` until the files or folders it came from change: the installed fonts
  ([`fonts.rs`](crates/app/src/fonts.rs)), the letters as they were drawn ([`letters.rs`](crates/app/src/letters.rs)), the packages with
  an application ([`installed.rs`](crates/core/src/installed.rs)), the places of the icons and the glass. The folder can be deleted at any time.
- The applications, their icons and the glass are prepared while the graphics are being set up ([`early.rs`](crates/app/src/early.rs)),
  and the window is asked for before either is done.
- Only the graphics driver of the chip in the computer is loaded ([`graphics.rs`](crates/app/src/graphics.rs)). With
  `APP_MANAGER_ALL_DRIVERS=1` all of them are.
- dpkg's and apt's own files are read directly instead of asking `dpkg-query` and `apt-mark`. A test compares the answers. Whatever
  decides about a removal still asks the commands.

A display scale is kept in the application's launcher and nowhere else: its command is led by `~/.local/share/app-manager/scaled`. The
launcher of a package is copied to `~/.local/share/applications` for that; the copy follows updates of the original, and goes when you go
back to *As screen* or delete the application. If App Manager is removed, the launchers start their applications as usual.

What is new is asked of `apt-get`, `flatpak` and snapd, and kept in `~/.cache/app-manager/updates.json` until one of them changes something.
`cargo run -p app-manager-core --example updates` prints it.

Data is matched by name. A folder is ticked for you only if the name is a clear match and no other application uses it. Everything else is shown unticked.

## Licence

[MIT](LICENSE). The icons in the window are from [Lucide](https://lucide.dev) ([ISC](crates/app/assets/icons/LICENSE)), and GPUI is Apache 2.0.
`vendor/cosmic-text` is by Jeremy Soller and contributors ([MIT](vendor/cosmic-text/LICENSE-MIT) or [Apache 2.0](vendor/cosmic-text/LICENSE-APACHE)).
`vendor/gpui_renderer_wgpu` and `vendor/gpui_platform_linux` are by Zed Industries and contributors ([Apache 2.0](vendor/gpui_renderer_wgpu/LICENSE-APACHE)).
`vendor/xwayland-satellite` is by Shawn Wallace and contributors, and it and the changes to it are under the
[Mozilla Public License 2.0](vendor/xwayland-satellite/LICENSE).
The look was studied from [RustyFiles](https://github.com/gelenmedya/rustyfiles); no code was taken from it.
