# Example scripts

Short scripts to use as they are, or to start your own from. Each is
run by a keyword you choose, with the words typed after it, and lists
what it prints in the bar. What a script prints is described under
Script commands in [Watson's README](../../app/README.md#script-commands).

| Script | Keyword to give it | What it does | Needs |
| --- | --- | --- | --- |
| [ids.py](ids.py) | `id` | New random IDs (UUIDs); `id 10` lists ten. Enter copies one. | Python 3 |
| [emoji.py](emoji.py) | `emoji` | Finds an emoji by name, such as `emoji heart`. Enter copies it. | Python 3 |
| [time.js](time.js) | `time` | The time now in a city, such as `time tokyo`; the keyword and a space alone lists them all. | Node.js |
| [base64.ps1](base64.ps1) | `b64` | The words in Base64, and Base64 back as text. | PowerShell |
| [password.py](password.py) | `pw` | New random passwords; `pw 32` makes them 32 characters long. | Python 3 |
| [todo.sh](todo.sh) | `todo` | Run on Enter: `todo buy milk` and Enter adds it to a list; `todo`, a space and Enter lists them. | sh (on Windows, from Git for Windows; see below) |
| [files.py](files.py) | `ff` | Files and folders in your home folder whose name has the words in it, each listed as it is found. | Python 3 |

## Adding one

1. Download the script, with the "Download raw file" button on its
   page, to a folder that will stay put, such as a `Scripts` folder in
   your home folder.
2. Open Settings (Ctrl+, in the bar, or Cmd+, on a Mac) and go to Scripts.
3. Give it a keyword, a name and the whole path of the file, and press Add.
4. Type the keyword, a space and some words in the bar.

Watson starts a script by its extension: `.py` with `python`
(`python3` on a Mac or Linux), `.js` with `node`, `.ps1` with
`powershell` and `.sh` with `sh`, which must be on your path. To use
another, such as `pwsh` or `py -3`, give it as the program in Settings.
On Windows, Git for Windows does not put `sh` on your path, so give
`C:\Program Files\Git\bin\sh.exe` as the program for `todo.sh`.

For `todo.sh`, also turn on "Run it only when Enter is pressed", so a
to-do is added once you have typed it all, not at each key. The list
is `todo.txt`, next to the script: to take a to-do off, edit that file.

A script runs as you, with nothing in its way: read one before you add
it, these included.

Passwords and IDs that are copied are kept in the clipboard history as
anything else copied is.

## Your own

Change the lists in `emoji.py` and `time.js` to suit you, or copy any
of these as a start: each reads the words from `WATSON_QUERY` and
prints one JSON object, or, as `files.py` and `todo.sh` do, one row
per line.
