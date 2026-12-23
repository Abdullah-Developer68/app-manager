<img src="assets/icon.svg" width="72" height="72" alt="">

# App Terminator

See every application installed on your computer, whatever it was installed with, and delete the ones you do not want.

* Lists Debian packages, Flatpaks, Snaps, AppImages and programs installed by hand, with their size and when they were updated.
* A bin on every row. It asks first, and shows what else would go.
* Two ways to delete: **App only**, or **App and its data**, where you tick which folders go.
* Data, AppImages and hand-installed programs go to the Trash, so they can be brought back.
* Parts of the system have a lock instead of a bin.

Written in Rust with [GPUI](https://www.gpui.rs), for Zorin OS and other Ubuntu-based desktops. The look is described in [docs/DESIGN.md](docs/DESIGN.md).

## Install

[Build the package](#build-it), then:

```sh
sudo apt install ./dist/app-terminator_0.1.0_amd64.deb
```

`app-terminator NAME` opens it with the question about that application already on screen. NAME is a package name, a Flatpak ID or the name in the menu.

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
sudo apt install build-essential dpkg-dev libxkbcommon-dev libxkbcommon-x11-dev libwayland-dev libxcb1-dev libx11-xcb-dev libfontconfig-dev
packaging/build-deb.sh   # writes dist/app-terminator_VERSION_ARCH.deb
cargo test --workspace   # deletes nothing outside its own temporary folders
```

## How it is put together

| Part | Does |
|---|---|
| `crates/core` | Finds applications and their data, works out what a removal takes along, carries it out. No window. |
| `crates/app` | The window. |
| `crates/helper` | Installed as `/usr/libexec/app-terminator-helper`. The only part that runs as root, through `pkexec`. It asks apt again what would go, and stops if that is not exactly what you agreed to, or if the system needs it. |

Data is matched by name. A folder is ticked for you only if the name is a clear match and no other application uses it. Everything else is shown unticked.

## Licence

[MIT](LICENSE). The icons in the window are from [Lucide](https://lucide.dev) ([ISC](crates/app/assets/icons/LICENSE)), and GPUI is Apache 2.0. The look was
studied from [RustyFiles](https://github.com/gelenmedya/rustyfiles); no code was taken from it.
