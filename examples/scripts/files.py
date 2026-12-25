"""Watson script: `ff` finds files and folders by name in your home folder.

Words: part of a name, such as `invoice` or `.pdf`. Looking can take a
while, so each one found is printed on a line of its own as soon as it
is found, and Watson lists it at once. The folders nearest your home
folder are looked in first; hidden ones are passed over. Watson's own
`f` finds files too: this one shows how a slow script lists rows as
it goes, and is a start for your own.
"""
import json
import os
import stat
import time
from collections import deque

LIMIT = 50  # Watson shows no more than this.
# Watson ends a script after five seconds. Python's own start and end
# can take a second or more on a busy computer, so stop looking well
# before.
STOP_AFTER = 2.5


def hidden(entry):
    if entry.name.startswith("."):
        return True
    # Windows marks a folder hidden, such as AppData, not by its name.
    return os.name == "nt" and bool(
        entry.stat(follow_symlinks=False).st_file_attributes
        & stat.FILE_ATTRIBUTE_HIDDEN)


words = os.environ.get("WATSON_QUERY", "").strip().lower()
if not words:
    raise SystemExit(0)

started = time.monotonic()
found = 0
folders = deque([os.path.expanduser("~")])
while folders and found < LIMIT and time.monotonic() - started < STOP_AFTER:
    folder = folders.popleft()
    try:
        entries = sorted(os.scandir(folder), key=lambda entry: entry.name)
    except OSError:
        continue  # Not allowed in, or gone.
    for entry in entries:
        try:
            if hidden(entry):
                continue
            is_folder = entry.is_dir(follow_symlinks=False)
        except OSError:
            continue
        if is_folder:
            folders.append(entry.path)
        if words in entry.name.lower():
            row = {
                "title": entry.name,
                "subtitle": folder,
                "icon": entry.path,
                "actions": [{"type": "open_file", "path": entry.path}],
            }
            # One line, flushed, so Watson has it now and not at the end.
            print(json.dumps(row), flush=True)
            found += 1
            if found == LIMIT:
                break
