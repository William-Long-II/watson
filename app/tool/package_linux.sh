#!/bin/sh
# Packs the Linux build as build/installer/Watson-<version>-linux-x64.tar.gz:
# one folder, `watson`, which is what the updater replaces whole.
#
#     flutter build linux --release && tool/package_linux.sh
set -eu
cd "$(dirname "$0")/.."

version=$(sed -n 's/^version: *\([0-9.]*\)+.*/\1/p' pubspec.yaml)
bundle=build/linux/x64/release/bundle
[ -x "$bundle/watson" ] || { echo "Build first: flutter build linux --release" >&2; exit 1; }

staging=$(mktemp -d)
trap 'rm -rf "$staging"' EXIT
cp -r "$bundle" "$staging/watson"
cp macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_256.png "$staging/watson/watson.png"
cp tool/linux_menu_entry.sh "$staging/watson/add-to-menu.sh"
chmod +x "$staging/watson/add-to-menu.sh"

mkdir -p build/installer
out="build/installer/Watson-$version-linux-x64.tar.gz"
tar -czf "$out" -C "$staging" watson
echo "$out"
sha256sum "$out"
