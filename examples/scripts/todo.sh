#!/bin/sh
# Watson script: `todo` adds the words to a to-do list on Enter, and
# with no words lists what is on it.
#
# Set it in Settings to run only when Enter is pressed, so a to-do is
# added once, when you have typed it all, and not at each key. The list
# is todo.txt, next to this script. Runs on macOS, Linux, and on
# Windows with Git for Windows, whose sh Watson starts.
list=todo.txt
words=$WATSON_QUERY

if [ -n "$words" ]; then
  # Printing nothing closes the bar: the to-do is added.
  printf '%s\n' "$words" >> "$list"
  exit 0
fi

# No words: one row per to-do, a line each, which Watson lists as they
# come. Backslashes and quotes are escaped for JSON, tabs made spaces.
[ -s "$list" ] || {
  printf '{"title": "Nothing to do", "subtitle": "Type todo, a space and a to-do, then Enter"}\n'
  exit 0
}
tr '\t' ' ' < "$list" | sed 's/\\/\\\\/g; s/"/\\"/g' | while IFS= read -r line; do
  [ -n "$line" ] && printf '{"title": "%s", "subtitle": "Enter copies it", "icon": "📝"}\n' "$line"
done
