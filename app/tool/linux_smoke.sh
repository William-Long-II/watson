#!/bin/sh
# Runs the built Watson on the X display it is given and checks what
# only a running app can show: that it starts, shows itself the first
# time, hides, answers its hotkey, and that a second copy hands over.
# Meant for xvfb in CI; it starts Openbox as the window manager. Given
# a path, it runs the Watson there instead of the one just built:
#
#     xvfb-run -a tool/linux_smoke.sh
set -eu
cd "$(dirname "$0")/.."
app=${1:-$PWD/build/linux/x64/release/bundle/watson}

home=$(mktemp -d)
export HOME="$home" XDG_DATA_HOME="$home/data" XDG_CONFIG_HOME="$home/config"
export WATSON_DEBUG=1

# Openbox keeps Alt+Space for its window menu; without that one key of
# its own, the combination is free for Watson to claim.
sed '/<keybind key="A-space">/,/<\/keybind>/d' /etc/xdg/openbox/rc.xml > "$home/openbox.xml"
openbox --config-file "$home/openbox.xml" &
wm=$!
sleep 1

shown() { xdotool search --onlyvisible --name '^Watson$' >/dev/null 2>&1; }

# Waits up to ten seconds for the bar to be on screen ($1 = yes) or off.
expect() {
  tries=0
  while [ "$tries" -lt 50 ]; do
    if shown; then now=yes; else now=no; fi
    [ "$now" = "$1" ] && return 0
    sleep 0.2
    tries=$((tries + 1))
  done
  echo "FAILED: $2" >&2
  xwininfo -root -tree >&2 || true
  xdotool getwindowfocus getwindowname >&2 || true
  xmodmap -pm >&2 || true
  exit 1
}

"$app" &
pid=$!
trap 'kill "$pid" "$wm" 2>/dev/null || true; rm -rf "$home"' EXIT

expect yes "a new installation shows the welcome"
kill -0 "$pid" || { echo "FAILED: Watson exited" >&2; exit 1; }
[ -f "$XDG_DATA_HOME/watson/settings.json" ] || { echo "FAILED: no settings written" >&2; exit 1; }

# The hotkey while it is open puts it away.
xdotool key alt+space
expect no "the hotkey hides the bar"

xdotool key alt+space
expect yes "the hotkey shows the bar"

xdotool key Escape
expect no "Esc hides the bar"

# A second copy shows the first one's bar and exits.
timeout 10 "$app" || { echo "FAILED: the second copy did not exit" >&2; exit 1; }
expect yes "a second copy shows the bar"
kill -0 "$pid" || { echo "FAILED: the first copy went with the second" >&2; exit 1; }

echo "Linux smoke test passed"
