#!/bin/sh
# Watson script: `pw` lists new random passwords to copy.
#
# Words: how long (8 to 64); none gives 20. Runs on macOS, Linux, and
# on Windows with Git for Windows, whose sh Watson starts.
length=${WATSON_QUERY:-20}
case $length in
  '' | *[!0-9]*) length=20 ;;
esac
[ "$length" -lt 8 ] && length=8
[ "$length" -gt 64 ] && length=64

# Letters, digits and a few signs that need no escaping in JSON.
printf '{"version": 2, "items": ['
for n in 1 2 3 4 5; do
  password=$(LC_ALL=C tr -dc 'A-Za-z0-9!#%+=?@_-' < /dev/urandom | head -c "$length")
  [ "$n" -gt 1 ] && printf ', '
  printf '{"title": "%s", "subtitle": "%s characters: Enter copies it", "icon": "🔑", "actions": [{"type": "copy_clipboard", "content": "%s"}]}' \
    "$password" "$length" "$password"
done
printf ']}\n'
