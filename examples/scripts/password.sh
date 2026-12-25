#!/bin/sh
# Watson script: `pw` lists new random passwords to copy.
#
# Words: how long (8 to 64); none gives 20. Runs on macOS, Linux, and
# on Windows with Git for Windows, whose sh Watson starts.
length=${WATSON_QUERY:-20}
case $length in
  '' | *[!0-9]* | ????*) length=20 ;;
esac
[ "$length" -lt 8 ] && length=8
[ "$length" -gt 64 ] && length=64

# Letters, digits and a few signs that need no escaping in JSON. The
# random bytes are read once and cut into five, since starting programs
# is slow on Windows and Watson gives a script five seconds. About a
# quarter of 8192 bytes are kept, far more than five times 64.
printf '{"version": 2, "items": ['
head -c 8192 /dev/urandom | LC_ALL=C tr -dc 'A-Za-z0-9!#%+=?@_-' | fold -w "$length" | {
  n=1
  while [ "$n" -le 5 ] && read -r password; do
    [ "$n" -gt 1 ] && printf ', '
    printf '{"title": "%s", "subtitle": "%s characters: Enter copies it", "icon": "🔑", "actions": [{"type": "copy_clipboard", "content": "%s"}]}' \
      "$password" "$length" "$password"
    n=$((n + 1))
  done
}
printf ']}\n'
