#!/bin/bash
# Looks through the source for slips, then installs the package in a sandbox and deletes, updates and scales made-up applications there.
# Needs bubblewrap. The sandbox has no network, a package database of its own, and can write to nothing outside a temporary folder.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 -I test/lint.py src
if [ "${1:-}" != --built ]; then sh packaging/build-deb.sh >/dev/null; fi

box=$(mktemp -d)
trap 'rm -rf "$box"' EXIT
mkdir -p "$box"/{etc/alternatives,opt,bin,libexec,launchers,polkit,doc,icons,home,repo,dpkg/{info,updates,triggers,alternatives,parts},apt/{lists/partial,mirrors},cache/archives/partial}
cp -r /etc/apt /etc/dpkg "$box/etc/" 2>/dev/null || true
rm -rf "$box"/etc/apt/{sources.list,sources.list.d,trusted.gpg.d,apt.conf.d}
mkdir -p "$box"/etc/apt/{sources.list.d,trusted.gpg.d,apt.conf.d}
echo "root:x:0:0:root:/home/test:/bin/sh" > "$box/etc/passwd"
echo "root:x:0:" > "$box/etc/group"
echo 'deb [trusted=yes] file:/run/box/repo ./' > "$box/etc/apt/sources.list"
echo 'APT::Sandbox::User "root";' > "$box/etc/apt/apt.conf.d/99test"
touch "$box/dpkg/available"
# What the package needs is there already, as far as this database knows
for name in pkexec libglib2.0-bin fontconfig libgdk-pixbuf2.0-bin librsvg2-common hicolor-icon-theme xwayland fonts-dejavu-core; do
    printf 'Package: %s\nStatus: install ok installed\nArchitecture: all\nMaintainer: Test <t@example.org>\nVersion: 1\nDescription: Stands for the real one\n\n' $name
    : > "$box/dpkg/info/$name.list"
done > "$box/dpkg/status"
# (whose folders stay when the last file in them goes)
printf '%s\n' /. /opt /usr /usr/bin /usr/libexec /usr/share /usr/share/applications /usr/share/doc /usr/share/polkit-1 /usr/share/polkit-1/actions \
    /usr/share/icons /usr/share/icons/hicolor /usr/share/icons/hicolor/index.theme > "$box/dpkg/info/hicolor-icon-theme.list"
cp /usr/share/icons/hicolor/index.theme "$box/icons/"
# `pkexec` that asks nobody, or refuses
cat > "$box/bin/pkexec" <<'X'
#!/bin/sh
[ ! -e /home/test/deny ] || { echo "Error executing command as another user: Request dismissed" >&2; exit 126; }
exec "$@"
X
chmod +x "$box/bin/pkexec"

# The programs of this computer, in a folder that can be written to
find /usr/bin -mindepth 1 -maxdepth 1 ! -name pkexec ! -name "app-manager*" -printf '/run/usr/bin/%f\0' | xargs -0 ln -s -t "$box/bin"

# made_up NAME VERSION [DEPENDS]
made_up() {
    local at=$box/made/$1; rm -rf "$at"; mkdir -p "$at"/{DEBIAN,usr/share/applications,opt/"$1"}
    printf 'Package: %s\nVersion: %s\nArchitecture: all\nMaintainer: Test <t@example.org>\nInstalled-Size: 40\n%sDescription: Made-up package %s\n' \
        "$1" "$2" "${3:+Depends: $3
}" "$1" > "$at/DEBIAN/control"
    printf '#!/bin/sh\necho %s %s\n' "$1" "$2" > "$at/opt/$1/$1"; chmod +x "$at/opt/$1/$1"
    printf '[Desktop Entry]\nType=Application\nName=ZZ %s\nExec=/opt/%s/%s %%U\n' "${1#zz-}" "$1" "$1" > "$at/usr/share/applications/$1.desktop"
    dpkg-deb --root-owner-group -b "$at" "$box/$4/$1_$2.deb" >/dev/null
}
mkdir "$box/old"
made_up zz-paint 1.0 "" old; made_up zz-lib 1.0 "" old; made_up zz-needs 1.0 zz-lib old
made_up zz-paint 2.0 "" repo; made_up zz-lib 2.0 "" repo
(cd "$box/repo" && dpkg-scanpackages . /dev/null > Packages 2>/dev/null)
cp dist/app-manager-asm_*_amd64.deb "$box/old/"
cp test/inside.sh "$box/"

bwrap --unshare-user --uid 0 --gid 0 --unshare-pid --unshare-net --die-with-parent --ro-bind / / --dev /dev --proc /proc --tmpfs /run --tmpfs /tmp --tmpfs /home \
    --tmpfs /var/log --tmpfs /root --bind "$box/home" /home/test --bind "$box/dpkg" /var/lib/dpkg --bind "$box/apt" /var/lib/apt --bind "$box/cache" /var/cache/apt \
    --bind "$box/etc" /etc --bind "$box/opt" /opt --ro-bind "$box" /run/box --ro-bind /usr /run/usr \
    --bind "$box/bin" /usr/bin --bind "$box/libexec" /usr/libexec --bind "$box/launchers" /usr/share/applications --bind "$box/doc" /usr/share/doc \
    --bind "$box/polkit" /usr/share/polkit-1/actions --bind "$box/icons" /usr/share/icons/hicolor \
    --clearenv --setenv PATH /usr/sbin:/usr/bin:/sbin:/bin --setenv HOME /home/test --setenv LANG C.UTF-8 --chdir /home/test bash /run/box/inside.sh
