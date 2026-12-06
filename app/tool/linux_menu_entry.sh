#!/bin/sh
# Puts Watson in the desktop's menu, pointing at the folder this script
# is in. Run it again after moving the folder.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
apps="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
mkdir -p "$apps"
cat > "$apps/com.watson.launcher.desktop" <<ENTRY
[Desktop Entry]
Type=Application
Name=Watson
Comment=Keyboard launcher
Exec="$here/watson"
Icon=$here/watson.png
Categories=Utility;
StartupWMClass=com.watson.launcher
ENTRY
echo "Added $apps/com.watson.launcher.desktop"
