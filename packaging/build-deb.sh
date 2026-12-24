#!/bin/bash
# Builds dist/app-manager_VERSION_ARCH.deb. Needs the packages listed in README.md under “Build it”.
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(sed -n 's/^version = "\(.*\)"/\1/p' Cargo.toml | head -1)
arch=$(dpkg --print-architecture)

cargo build --release --locked -p app-manager -p app-manager-helper -p app-manager-scale

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
root=$stage/root
install -Dm755 target/release/app-manager "$root/usr/bin/app-manager"
install -Dm755 target/release/app-manager-helper "$root/usr/libexec/app-manager-helper"
install -Dm755 target/release/app-manager-scale "$root/usr/libexec/app-manager-scale"
# Launchers made by App Terminator, as this was called before 0.3.0, ask for its program until App Manager has been opened once.
ln -s app-manager-scale "$root/usr/libexec/app-terminator-scale"
install -Dm644 packaging/app-manager.desktop "$root/usr/share/applications/app-manager.desktop"
install -Dm644 packaging/app-manager.policy "$root/usr/share/polkit-1/actions/app-manager.policy"
install -Dm644 assets/icon.svg "$root/usr/share/icons/hicolor/scalable/apps/app-manager.svg"
install -Dm644 crates/app/assets/icons/LICENSE "$root/usr/share/doc/app-manager/LICENSE.lucide"
install -Dm644 vendor/gpui_renderer_wgpu/LICENSE-APACHE "$root/usr/share/doc/app-manager/LICENSE.gpui"
install -Dm644 vendor/cosmic-text/LICENSE-MIT "$root/usr/share/doc/app-manager/LICENSE.cosmic-text"
# The Mozilla licence asks that whoever gets the program can find the source.
doc=$root/usr/share/doc/app-manager/LICENSE.xwayland-satellite
{
    echo "app-manager-scale contains xwayland-satellite, by Shawn Wallace and contributors, with changes. Its source is at"
    echo "https://github.com/Abdullah-Developer68/app-terminator/tree/main/vendor/xwayland-satellite"
    echo
    cat vendor/xwayland-satellite/LICENSE
} > "$doc"
chmod 644 "$doc"

# The libraries it is linked to; the others are opened while it runs, or are programs it calls.
mkdir -p "$stage/debian"
echo 'Source: app-manager' > "$stage/debian/control"
linked=$(cd "$stage" && dpkg-shlibdeps --ignore-missing-info -O -eroot/usr/bin/app-manager -eroot/usr/libexec/app-manager-helper -eroot/usr/libexec/app-manager-scale 2>/dev/null | sed -n 's/^shlibs:Depends=//p')

mkdir -p "$root/DEBIAN"
cat > "$root/DEBIAN/control" <<CONTROL
Package: app-manager
Version: $version
Architecture: $arch
Maintainer: App Manager <app-manager@localhost>
Installed-Size: $(du -sk "$root/usr" | cut -f1)
Depends: $linked, libwayland-client0, libegl1, libvulkan1, mesa-vulkan-drivers | vulkan-driver, libglib2.0-bin, pkexec, xdg-utils, hicolor-icon-theme, xwayland, fontconfig
Conflicts: app-terminator
Replaces: app-terminator
Section: admin
Priority: optional
Description: See, update, scale and delete the apps on your computer
 Lists the applications installed from Debian packages, Flatpak and Snap,
 AppImages, and those installed by hand. Updates can be installed for one
 application or for everything at once. Each application can be deleted on its
 own or together with its settings and data, and given a display scale of its
 own.
CONTROL

mkdir -p dist
dpkg-deb --root-owner-group -Zxz -b "$root" "dist/app-manager_${version}_${arch}.deb"
