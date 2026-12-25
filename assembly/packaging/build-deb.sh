#!/bin/sh
# Builds ../dist/app-manager-asm_VERSION_amd64.deb. Needs `as` and `ld` (binutils) and dpkg-deb, nothing else.
# Every name in it differs from those of the package app-manager, so that both can be installed.
set -eu
cd "$(dirname "$0")/.."
version=$(sed -n 's/.*"app-manager-asm \([0-9.]*\)\\n".*/\1/p' src/main.s)
[ -n "$version" ]

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
OUT=$stage/build sh build.sh
root=$stage/root
name=app-manager-asm
put() { install -D -m "$1" "$2" "$root/$3"; }
for file in "usr/bin/$name" "usr/libexec/$name-helper" "usr/libexec/$name-scale"; do
    put 755 "$stage/build/${file##*/}" "$file"
    strip "$root/$file"
done
put 644 packaging/$name.desktop usr/share/applications/$name.desktop
put 644 packaging/$name.policy usr/share/polkit-1/actions/$name.policy
put 644 ../assets/icon.svg usr/share/icons/hicolor/scalable/apps/$name.svg
put 644 ../LICENSE usr/share/doc/$name/copyright
put 644 ../crates/app/assets/icons/LICENSE usr/share/doc/$name/LICENSE.lucide
{
    echo "The display layer of $name-scale follows the design of xwayland-satellite, by Shawn Wallace and contributors, and is under the"
    echo "same licence. Its source is at https://github.com/Abdullah-Developer68/app-manager in the folder assembly/src."
    echo
    cat ../vendor/xwayland-satellite/LICENSE
} > "$root/usr/share/doc/$name/LICENSE.display-layer"
chmod 644 "$root/usr/share/doc/$name/LICENSE.display-layer"

mkdir "$root/DEBIAN"
cat > "$root/DEBIAN/control" <<CONTROL
Package: $name
Version: $version
Architecture: amd64
Maintainer: App Manager <app-manager@localhost>
Installed-Size: $(du -sk "$root/usr" | cut -f1)
Depends: pkexec, libglib2.0-bin, fontconfig, libgdk-pixbuf2.0-bin, librsvg2-common, hicolor-icon-theme, xwayland
Recommends: fonts-dejavu-core | fonts-liberation
Section: admin
Priority: optional
Description: See, update, scale and delete the apps on your computer (in assembly)
 App Manager written once more, in nothing but x86-64 assembly: no compiler,
 no libraries. It can be installed next to the package app-manager, and keeps
 its files and settings apart.
 .
 Lists the applications installed from Debian packages, Flatpak and Snap,
 AppImages, and those installed by hand. Updates can be installed for one
 application or for everything at once. Each application can be deleted on its
 own or together with its settings and data, and given a display scale of its
 own.
CONTROL

mkdir -p dist
dpkg-deb --root-owner-group -Zxz -b "$root" "dist/${name}_${version}_amd64.deb"
