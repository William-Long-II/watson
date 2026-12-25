#!/bin/sh
# Watson script: `todo` adds the words to a to-do list on Enter, and
# with no words lists what is on it.
#
# Set it in Settings to run only when Enter is pressed, so a to-do is
# added once, when you have typed it all, and not at each key. The list
# is todo.txt, next to this script: edit it to take a to-do off. Runs on
# macOS, Linux, and on Windows with Git for Windows, whose sh Watson
# starts.
list=todo.txt
words=$WATSON_QUERY

if [ -n "$words" ]; then
  # A list edited by hand may not end with a newline; without one the
  # to-do would join on to the last.
  if [ -s "$list" ] && [ -n "$(tail -c 1 "$list")" ]; then
    printf '\n' >> "$list"
  fi
  # Printing nothing closes the bar: the to-do is added.
  printf '%s\n' "$words" >> "$list"
  exit 0
fi

# No words: one row per to-do, a line each, which Watson lists as they
# come. Blank lines are passed over, Windows line ends dropped, tabs
# made spaces, and backslashes and quotes escaped for JSON.
if ! grep -q '[^[:space:]]' "$list" 2>/dev/null; then
  printf '{"title": "Nothing to do", "subtitle": "Type todo, a space and a to-do, then Enter"}\n'
  exit 0
fi
tr -d '\r' < "$list" | tr '\t' ' ' | grep '[^ ]' | sed 's/\\/\\\\/g; s/"/\\"/g
s/.*/{"title": "&", "subtitle": "Enter copies it", "icon": "📝"}/'
