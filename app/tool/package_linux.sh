#!/bin/sh
# Packs the Linux build two ways, in build/installer:
#
#   Watson-<version>-linux-x64.tar.gz   one folder, `watson`, which is
#                                       what the updater replaces whole
#   Watson-<version>-linux-amd64.deb    the same folder under /opt/watson,
#                                       with a menu entry and
#                                       `watson-launcher` on the path
#
#     flutter build linux --release && tool/package_linux.sh
#
# The .deb wants dpkg-deb and dpkg-shlibdeps (dpkg-dev), and is left
# out where there are none.
set -eu
cd "$(dirname "$0")/.."

version=$(sed -n 's/^version: *\([0-9.]*\)+.*/\1/p' pubspec.yaml)
bundle=build/linux/x64/release/bundle
icon=macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_256.png
[ -x "$bundle/watson" ] || { echo "Build first: flutter build linux --release" >&2; exit 1; }

staging=$(mktemp -d)
trap 'rm -rf "$staging"' EXIT
cp -r "$bundle" "$staging/watson"
cp "$icon" "$staging/watson/watson.png"
cp tool/linux_menu_entry.sh "$staging/watson/add-to-menu.sh"
chmod +x "$staging/watson/add-to-menu.sh"

mkdir -p build/installer
out="build/installer/Watson-$version-linux-x64.tar.gz"
tar -czf "$out" -C "$staging" watson
echo "$out"
sha256sum "$out"

if ! command -v dpkg-deb >/dev/null || ! command -v dpkg-shlibdeps >/dev/null; then
  echo "No dpkg-deb or dpkg-shlibdeps here: no .deb made" >&2
  exit 0
fi

# Debian has a `watson` of its own, a time tracker, so the package and
# the command are `watson-launcher`.
root="$staging/deb"
mkdir -p "$root/DEBIAN" "$root/opt" "$root/usr/bin" \
  "$root/usr/share/applications" "$root/usr/share/icons/hicolor/256x256/apps"
cp -r "$bundle" "$root/opt/watson"
cp "$icon" "$root/opt/watson/watson.png"
# Tells Watson it cannot replace itself: see linuxPackaged.
echo deb > "$root/opt/watson/packaged"
ln -s /opt/watson/watson "$root/usr/bin/watson-launcher"
cp "$icon" "$root/usr/share/icons/hicolor/256x256/apps/com.watson.launcher.png"
cat > "$root/usr/share/applications/com.watson.launcher.desktop" <<ENTRY
[Desktop Entry]
Type=Application
Name=Watson
Comment=Keyboard launcher
Exec=watson-launcher
Icon=com.watson.launcher
Categories=Utility;
StartupWMClass=com.watson.launcher
ENTRY
chmod -R u=rwX,go=rX "$root"

# The libraries it needs, as the packages of this machine name them.
mkdir -p "$staging/shlibs/debian"
: > "$staging/shlibs/debian/control"
libraries=$(find "$root/opt/watson" -name '*.so' | sed 's/^/-e/')
depends=$(cd "$staging/shlibs" && dpkg-shlibdeps -O --ignore-missing-info \
  -l"$root/opt/watson/lib" -e"$root/opt/watson/watson" $libraries \
  | sed -n 's/^shlibs:Depends=//p')
[ -n "$depends" ] || { echo "dpkg-shlibdeps named no libraries" >&2; exit 1; }

# libsqlite3-0 is opened only as browser history is read, and
# libsecret-1-0 only as a key is kept, so dpkg-shlibdeps cannot see them.
cat > "$root/DEBIAN/control" <<CONTROL
Package: watson-launcher
Version: $version
Section: utils
Priority: optional
Architecture: amd64
Maintainer: William-Long-II <William-Long-II@users.noreply.github.com>
Installed-Size: $(du -sk "$root/opt" "$root/usr" | awk '{ sum += $1 } END { print sum }')
Depends: $depends
Recommends: xdg-utils, libglib2.0-bin, dbus, libsqlite3-0, libsecret-1-0
Homepage: https://github.com/William-Long-II/watson
Description: Keyboard launcher
 Watson opens apps, files and windows, and runs commands, from a bar
 that a hotkey brings up.
CONTROL

deb="build/installer/Watson-$version-linux-amd64.deb"
dpkg-deb --root-owner-group --build "$root" "$deb" >/dev/null
echo "$deb"
sha256sum "$deb"
