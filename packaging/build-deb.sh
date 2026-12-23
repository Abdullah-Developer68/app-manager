#!/bin/bash
# Builds dist/app-terminator_VERSION_ARCH.deb. Needs the packages listed in README.md under “Build it”.
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(sed -n 's/^version = "\(.*\)"/\1/p' Cargo.toml | head -1)
arch=$(dpkg --print-architecture)

cargo build --release --locked -p app-terminator -p app-terminator-helper

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
root=$stage/root
install -Dm755 target/release/app-terminator "$root/usr/bin/app-terminator"
install -Dm755 target/release/app-terminator-helper "$root/usr/libexec/app-terminator-helper"
install -Dm644 packaging/app-terminator.desktop "$root/usr/share/applications/app-terminator.desktop"
install -Dm644 packaging/app-terminator.policy "$root/usr/share/polkit-1/actions/app-terminator.policy"
install -Dm644 assets/icon.svg "$root/usr/share/icons/hicolor/scalable/apps/app-terminator.svg"
install -Dm644 crates/app/assets/icons/LICENSE "$root/usr/share/doc/app-terminator/LICENSE.lucide"

# The libraries it is linked to; the others are opened while it runs, or are programs it calls.
mkdir -p "$stage/debian"
echo 'Source: app-terminator' > "$stage/debian/control"
linked=$(cd "$stage" && dpkg-shlibdeps --ignore-missing-info -O -eroot/usr/bin/app-terminator -eroot/usr/libexec/app-terminator-helper 2>/dev/null | sed -n 's/^shlibs:Depends=//p')

mkdir -p "$root/DEBIAN"
cat > "$root/DEBIAN/control" <<CONTROL
Package: app-terminator
Version: $version
Architecture: $arch
Maintainer: App Terminator <app-terminator@localhost>
Installed-Size: $(du -sk "$root/usr" | cut -f1)
Depends: $linked, libwayland-client0, libegl1, libvulkan1, mesa-vulkan-drivers | vulkan-driver, libglib2.0-bin, pkexec, xdg-utils, hicolor-icon-theme
Section: admin
Priority: optional
Description: See every installed app and delete the ones you do not want
 Lists the applications installed from Debian packages, Flatpak and Snap,
 AppImages, and those installed by hand. Each one can be deleted on its own
 or together with its settings and data.
CONTROL

mkdir -p dist
dpkg-deb --root-owner-group -Zxz -b "$root" "dist/app-terminator_${version}_${arch}.deb"
