# Watson

Watson 2, written in Flutter. It replaced the Tauri app that was
Watson 1 and shares no code or data files with it; that app is in this
repository's history, last at the tag `v1.8.0`.

Windows, macOS and Linux.

## Run, test, time

Needs the Flutter SDK and the Visual Studio C++ build tools.

```
flutter test
flutter build windows --release
build\windows\x64\runner\Release\watson.exe
```

Alt+Space opens the bar (Option+Space on a Mac). Esc, the same keys
again, or clicking elsewhere closes it. "Quit Watson" in the bar, or in
the menu of its icon, quits. A second copy shows the bar of the first and
exits.

`tool\drive.ps1` presses real keys against the release build and prints
hotkey-to-visible time, whether focus was taken and given back, memory,
and keystroke-to-frame time:

```
powershell -ExecutionPolicy Bypass -File tool\drive.ps1 -Rounds 20
```

Run it after any change to the window, focus or search path.

`tool\measure_index.dart` walks folders of your own and prints how long
the walk takes, how much lies past its limits, and what the kept index
and a search cost. It prints numbers only:

```
dart run tool\measure_index.dart C:\some\large\folder
```

Measured in December 2026 on a tree of 1.15 million files and folders:

| | |
| --- | --- |
| The walk as shipped (six deep, 100,000 entries) | 3.9 s cold, 0.8 s warm, off the UI thread |
| The same with no limit on entries | 906,000 entries, 10.5 s |
| With no limits at all | 1,151,000 entries, 44 s |
| The kept index of 100,000 | 2.5 MB, written in 30 ms, read in 56 ms |
| A search of 20,000, in one go | 2 to 9 ms |
| A search of 100,000, a part at a time | 8 to 16 ms to the answer, the UI held up 5 ms at most |
| A search of 500,000, a part at a time | 54 to 78 ms to the answer, the UI held up 2 ms at most |

A list of more than 20,000 is looked through 4,000 at a time, with
keys and frames seen to in between, so a search no longer sets the
limit: the answer takes longer on a longer list, and typing does not.
Six deep holds 78% of that tree, and the limit on entries is reached
first. The usual Desktop, Documents and Downloads of the same machine
hold 333 entries, walked in 13 ms. The limits stay for now; what a
higher one costs is the walk and the memory, not the typing.

## Layout

| Folder | Holds | May import |
|---|---|---|
| `lib/search` | Matching, ranking, usage counts, the `SearchSource` contract | Dart only |
| `lib/apps` | The apps source and the `AppCatalog` contract | `search` |
| `lib/calc` | Arithmetic, unit and currency conversion and their source | `search` |
| `lib/web` | Web searches and their source | `search` |
| `lib/clipboard` | Clipboard history and its source | `search` |
| `lib/switcher` | Open windows and browser tabs as results | `search`, `platform` |
| `lib/browsers` | Bookmarks and history read from the browsers' own files, and their source | `search` |
| `lib/files` | Files and folders by name, the walk that finds them, the watch that keeps them current and the copy kept between runs | `search` |
| `lib/notes` | Notes as text files, and their source | `search` |
| `lib/snippets` | Snippets, their variables and their source | `search` |
| `lib/emoji` | The emoji and symbol table, read once from `assets/emoji`, and its source | `search` |
| `lib/scenes` | Scenes, what each line of one opens, and their source | `search` |
| `lib/scripts` | Script commands: how one is run and what it may print | `search`, `platform` |
| `lib/update` | Releases: reading the manifest, fetching and checking an installer | `platform` |
| `lib/commands` | Watson's own commands as results | `search`, `clipboard`, `snippets` |
| `lib/platform` | Contracts for what the OS provides | Dart only |
| `lib/platform/channel_platform.dart` | The contracts that only talk to the runner, shared by every OS | `platform` |
| `lib/platform/macos` | The Mac side of the contracts that differ; the runner is `macos/Runner` | `platform`, `apps` |
| `lib/platform/windows` | Win32 bindings and the Windows side of each contract | `platform`, `apps` |
| `lib/state` | Riverpod providers and the bar's controller | everything above |
| `lib/ui` | Widgets and the theme | `state`, `search` |
| `lib/platform/linux` | The Linux side of the contracts that differ; the runner is `linux/runner` | `platform`, `apps` |
| `windows/runner` | The native window: hotkey, show, hide, focus | |

`main.dart` is the only place the real Windows classes are named.

## Rules

- **A source answers a keystroke from memory.** `SearchSource.search`
  runs on the UI thread on every key. Anything slow goes in `refresh`,
  which fills the snapshot `search` reads. The Tauri app's slow
  keystrokes came from breaking this. A long list of files is the one
  thing too big for that: `search` gives what it has, and
  `FilesSource.answer` looks through the rest a part at a time.
- **The OS sits behind a contract.** Providers for the window, opener,
  icons, app catalog and usage file have no default, so a test that
  forgets a fake fails instead of touching the machine. Fakes are in
  `test/support/fakes.dart`.
- **No plugins.** Plugin builds need Windows Developer Mode. Native
  work goes in `windows/runner` or in hand-bound FFI under
  `lib/platform/windows`.
- **The window never resizes.** It is 720 x 468 logical pixels; the
  list scrolls inside it.
- **Colours and sizes come from `lib/ui/theme.dart`.** Widgets read
  `Palette.of(context)` and `Metrics`; none names a colour.

## Look

The bar follows the command palette in Shush, so the two apps read as
one family: the same cool dark and warm light surfaces, amber for the
row in focus and the letters that matched, JetBrains Mono (Open Font
License, in `assets/fonts`) for key caps and the quieter half of a row,
and a 110 ms fade as the bar arrives. The values are in
`lib/ui/theme.dart`; no Shush code is copied.

## Data

`assets/emoji/table.txt` is the emoji and symbols the bar finds, one
per line: kind, character, name and keywords. `tool/emoji_table.dart`
makes it from Unicode's `emoji-test.txt` and CLDR's English
annotations (`common/annotations/en.xml`), both under the Unicode
License v3 kept beside it; run it again when Unicode publishes a new
version. It is read once, when the bar first starts, and kept.

`%APPDATA%\Watson\next\usage.json` holds how often each result was
opened, and after which first letters of a query (up to four, of the
first word only, so what follows a keyword is never kept; 1,000 pairs
at most). It is written beside itself and renamed, and a file that cannot
be read is set aside as `usage.json.unreadable`.

`clipboard.json` holds the last hundred things copied, and every
entry pinned besides: text as it was,
files as their paths, and pictures as the names of PNGs in the
`clipboard` folder beside it (the last twenty, and the pinned). None
of it is encrypted, and only pinned entries stay past a month. A list
that cannot be read is set aside as `clipboard.json.unreadable`, and
the pictures it names are kept while it is there; one that another
program is holding is not written over.
Turning the history off in Settings stops recording and forgets
everything, pinned too; images and files each have their own switch.
"Empty" there clears the file and the pictures but keeps what is
pinned.

`icons.bin` beside it holds the icons from the last run, so a launch
draws them in about a tenth of a second and then asks Windows again in
the background, replacing any that changed. It can be deleted at any
time.

`settings.json` holds the theme, the colour scheme, the hotkey, whether
use affects the order, the web searches, the snippets and the folders
files are looked for in, and whether the welcome has been shown: an
installation with no such file yet is a new one. Anything in it that this version does not understand keeps
its default. A file that cannot be read as settings at all is renamed
to `settings.json.unreadable` and Watson starts with its own, saying so
under About; one that another program is holding is not written over.

About in Settings writes all of that to `watson-settings.json` in a
folder you choose, and reads such a file back in, which is how settings
go from one computer to another. The file is `settings.json` with
`"format": "watson-settings"` and `"version": 1` added, and nothing is
taken from a file without them. Reading one in replaces the settings
here, except that folders which are not on this computer are left out
(with none of them here, yours are kept), a hotkey another app holds is
not taken, and one that needs Cmd is taken only on a Mac. Scripts are
never taken, since a script is a program that runs as its keyword is
typed; Watson says how many it left out. Notes, the clipboard history
and what was opened most are not in it.

"Same settings on each computer", also under About, keeps the settings
in step through a folder you pick on each computer, one that OneDrive,
iCloud Drive or Dropbox keeps in step (`lib/state/settings_sync.dart`).
Watson keeps `watson-settings.json` there in the same format, read
through the same rules as an import, with `"changed"` added: when each
setting was last changed, in milliseconds. This computer's times, and
the folder, are in `sync.json` beside `settings.json`. Each setting goes
whichever way it was changed last, so a theme changed on one computer and
a snippet on another both stay; a list (snippets, scenes, web searches)
counts as one setting. A setting with no time, as in a file written by
Export, counts as newer than one never changed here. Every change is
written to the folder at once, and the folder is looked at when Watson
starts, when the bar shows and every 30 seconds, reading only the
file's time unless it changed. A file the cloud kept from another
computer in place of this one's is put right on the next look.
Copies the cloud makes of a file in dispute (`watson-settings (1).json`
and the like) are not read.

Scripts never go into the folder nor come out of it, nor do the folders
files and notes are found in (they are this computer's own), whether
the welcome was shown, the clipboard history and its switches (turning
the history off deletes it), notes, browser bookmarks and history, or
what was opened most. A hotkey that needs Cmd stays in
the folder but is taken only on a Mac, and one another app holds here
is not taken. Settings in the folder from a newer Watson, or a file
there that is not settings, are neither taken nor written over, and
Settings says so. Keys this version does not know are kept when it
writes. When the folder picked already has settings, Watson asks
whether to use them or put this computer's there; taking the folder's
keeps those here first as `settings.before-sync.json` beside
`settings.json`. Stop leaves the folder's file where it is.

"Start at sign-in" is not in that file: Windows holds it, as a `Watson`
value under `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`
that points at the running executable.

## Settings

Ctrl+, in the bar (Cmd+, on a Mac), the gear in its footer, or "Settings" in the
notification-area menu. Settings takes the bar's place in the same
window, with sections down the left as in Shush; Esc goes back to
search. While it is up the window stays open when another window takes
focus, and the hotkey closes it. Drag it by the sidebar or the page
heading; the next show puts the window back in the middle.

A colour scheme is a `Palette` in `lib/ui/schemes.dart`. "Watson"
follows the light or dark theme; each of the others brings all its own
colours, accent included.

"New" under Appearance makes a scheme of your own, a copy of the
colours in use, and puts it in use so the window shows each change as
it is typed. It has a name and five colours, each written as
`#RRGGBB`: background, text, border, selected row and accent. The
rest are worked out in `paletteOf` in `lib/ui/schemes.dart`: whether
the scheme is dark follows from its background, and the quieter texts
are its text faded toward that background. Something that is not a
colour is said to be so and is not kept. They are in `settings.json`
as `customSchemes`, and so travel in an exported settings file.

## Where it stands

Done:

- Hotkey bar that takes focus and gives it back
- Single instance: a second copy has the first show its bar and
  exits, and takes the place of a first that no longer answers
- A window whose drawing has stopped is noticed and Watson started
  afresh (Windows); Quit never waits on one for more than three seconds
- Start Menu apps and packaged (Store) apps, with real icons
- Arithmetic and unit conversions in the bar; Enter copies the answer.
  Length, area, weight, temperature, volume, time (nanoseconds to
  years), speed, pressure, energy and data sizes: KB to PB in thousands
  as drives are sold, KiB to PiB in 1024s as Windows shows them, so
  `1 tb in gib` says why a new drive looks smaller. So `1 kb` is 1000
  bytes, where Explorer's "1 KB" is `1 kib`.
- Dates: `today + 45d`, `2026-12-08 - 90 days`, `days until 2027-03-01`,
  `days since 1/2/2026`, `2027-03-01 - today` and `weekday of 2027-01-01`;
  a date alone shows its weekday. ISO dates, and numeric ones with a
  four-figure year in the order the locale's name suggests: month first
  for US English, year first for Chinese, Japanese, Korean, Hungarian,
  Lithuanian, Mongolian, Swedish and Canada, day first otherwise. The
  month is written out, so a wrong guess shows. Years run 1583 to 9999,
  so `1500/5/3` stays a sum. Enter copies an ISO date or a number of
  days.
- The last answer: `ans` is the last number copied from the calculator,
  and an expression that starts with an operator (`* 2`, `/ 4`, `^ 2`,
  `mod 5`) carries on from it. A leading `-` is still a negative number.
  It works in arithmetic and bases, not in unit, currency, date or time
  conversions, and is kept while Watson runs.
- Number bases: `0xFF`, `0b1010` and `0o17` are numbers, alone or in
  arithmetic, and `255 in hex`, `in binary`, `in octal` or `in decimal`
  give a whole number back with its prefix.
- Time zones: `time in Tokyo`, `now in UTC`, `3pm PST in London`,
  `9:30am new york to london`, `noon ET in Kolkata`. Places are the cities
  of the zones the OS keeps, IANA names, UTC±hh:mm, a few abbreviations
  each for one offset (PST; CET; IST is India's, BST Britain's and CST
  the US's) and PT, MT, CT and ET,
  which keep US summer time. Windows asks its own ICU; macOS and Linux
  read /usr/share/zoneinfo once, the first time a time is asked. No
  network. The clock is 12-hour where dates are written month first.
- Currency conversions (`100 USD to EUR`, `€20 in gbp`) at the European
  Central Bank's daily rates, for each currency it sets. They are
  fetched only once a conversion is typed, at most once a day, and
  kept in `rates.json`; the row says which day's rates it used. Offline
  it answers from the last kept, and with none it says nothing. Fetching
  asks www.ecb.europa.eu and nothing else; Settings → Search → Currency
  conversion turns it off, and with it the conversions. An amount with
  a comma is taken only as thousands (`1,000`): `1,5` is not answered.
- Web searches by keyword (`g flutter`), typed addresses, and a list of
  search sites editable in Settings
- Clipboard history: `cb` lists copied text, pictures and files, and
  Enter pastes one into the app you came from; copies marked private
  are never recorded, nor copies made in the apps listed in Settings
  (password managers, to begin with). Each runner names the app: on
  Windows the program that owns the clipboard, on a Mac the app in
  front, on Linux the window with the keyboard (X11 only). Pinned entries are listed first and kept.
  Shift+Enter marks text and files; with any marked, Enter pastes
  them all, one to a line, in the order they were marked, and
  Ctrl+Enter pastes just the chosen one. What is pasted together is
  kept in the history as one entry. Marks go when the bar closes
- Snippets: text kept in Settings, found by name or by a keyword of
  its own, or listed with `sn`; Enter pastes it, with `{date}`,
  `{time}` and `{clipboard}` filled in (`{date:%d/%m/%Y}` takes a
  `strftime` format). `{input:Name}` asks for Name in the bar first,
  once however often it is used; Escape then goes back to the search
  and pastes nothing
- Scenes: apps, folders, files and web addresses kept together in
  Settings, one on each line, found by name or by a keyword of their
  own, or listed with `sc` and a space; Enter opens them all in order
- Script commands: a keyword runs a script of your own with what is
  typed after it, and the JSON it prints becomes the list; or, set so,
  runs it once on Enter, for a script that does something
- Open windows by title or app, and the tabs of Chrome, Edge, Brave,
  Firefox, Vivaldi and Opera by title; `w` and a space lists them
  all, the last used first; Enter switches
- Bookmarks of Chrome, Edge, Brave, Vivaldi, Opera and Firefox, every
  profile, listed under apps; `h` and a space lists the pages visited
  lately, the latest first, and `h github` those with github in their
  title or address. Both are read from the browsers' files on this
  computer when the bar comes up, at most once a minute and only when
  a file changed; each can be turned off in Settings
- Notes: `n words` starts one, `n` and a space lists them; each is a
  `.md` file in the notes folder, found by its first line and written
  in a page of the window that saves as it is left
- Files and folders by name, from Desktop, Documents and Downloads or
  the folders chosen in Settings; listed under apps, or alone with
  `f name`; Enter opens one and Ctrl+Enter (Cmd+Enter on a Mac) shows it in its
  folder. Its action list also has Open with… (not on Linux), Copy
  path, Copy file (or folder), Properties (Get Info on a Mac) and Move to Recycle
  Bin (Trash), which asks for a second Enter
- `f` and a space with nothing more lists the files opened lately, newest
  first, from the OS's own record: Recent Items on Windows, the last-used
  dates Spotlight keeps on a Mac (the last month, in the home folder), and
  `recently-used.xbel` on Linux. Files that have gone are left out.
- A kind of file after `f`: `f report .pdf` or `f .pdf report` finds
  PDFs alone, `f .pdf .docx` either; `f folder: report` or `f report\`
  (a separator after a name, not a path) finds folders alone.
- On a Mac, files across the home folder are found through Spotlight
  (`mdfind`), beside what the folders hold, less Library and hidden
  folders (iCloud Drive is kept); if it fails, the folders answer for
  a minute.
- On Windows, when Everything (voidtools) is running, files are found
  through it on every disk (the newest that match, and those whose names
  start with what is typed) beside what the folders hold;
  hidden and system files, shortcuts and node_modules are still left
  out. Asked through its window, so nothing more is installed. If it
  does not answer, the folders are used for a minute. Settings → Files
  says which is in use.
- Tab completes: on a row that opens a list (Clipboard History, Find
  Files, a script command) it puts that keyword in the bar, and on the
  web offer it makes the search its keyword's. On a folder it puts
  `f`, the folder's path and a separator in the bar, which lists what
  is in the folder (as far as the chosen folders are known), so the
  bar walks folders; Shift+Tab, or Backspace over the separator, goes
  up.
- Up with nothing typed puts back what was typed before the last thing
  opened, and each press after goes further back: twenty at most, kept
  only while Watson runs. So once something has been opened, Up on an
  empty bar no longer comes round to the last row; Down still moves.
- System commands, found by name from letters typed together at the
  start of a word: Lock Screen, Sleep, Restart, Shut Down, Sign Out (Log Out on a Mac) and
  Empty Recycle Bin (Empty Trash). Those that cannot be taken back say
  so on the row at the first Enter or click, and are done at the
  second. Windows uses its own calls and `shutdown.exe`, which lets an
  app with unsaved work say no; a Mac, AppleScript and `pmset`; Linux,
  `loginctl`, `systemctl` and `gio`. On Windows, Sleep hibernates where
  hibernation is turned on. Those that ask are not counted as used, so
  never come under Recent. On Linux, Sign Out asks GNOME or Xfce to
  log out, and elsewhere ends the session without asking apps to save.
- System controls, found the same way: Mute Sound, Unmute Sound,
  Volume Up, Volume Down, Brightness Up, Brightness Down, Dark Mode and
  Light Mode. Up and Down move by 10; `volume 40` or `bri 70%` (a name,
  or three letters of it, and a number up to 100) sets the level, and
  setting the volume unmutes the sound. Where sound plays is chosen by
  the output's name, such as `headphones`, or from all of them with
  `sound` or `output`; the one in use says so. The outputs are asked
  each time the bar opens, so one plugged in since is there. On
  Windows the runner uses the OS's own sound, WMI and DDC/CI calls:
  brightness reaches a laptop's own screen and any other screen that
  answers over DDC/CI (many turn it off), all set alike, and the output
  is chosen for apps, system sounds and calls alike, as the taskbar's
  quick settings do. On a Mac, the volume and dark mode are
  AppleScript (dark mode, like Lock Screen, needs Watson let control
  System Events), the output is Core Audio's, and brightness reaches
  only the Mac's own screen. On Linux, sound is `pactl` (PulseAudio or
  PipeWire), brightness `brightnessctl` and dark mode GNOME's colour
  scheme, which other desktops may not follow. Where a level cannot be
  read, Up and Down do nothing.
- Snapping the window the bar was opened over: Left Half, Right Half,
  Maximise Window, Centre Window and, unless there is one screen, Next
  Screen. Found from the start of a word, so `left` or `max` is
  enough, and as the US spells them too. An app named as well comes
  first. The window keeps its frame inside the half, as each
  OS draws it. Centre keeps the window's size; one that fills the screen
  is centred at two thirds of it. A window that cannot be resized is
  only moved. On a Mac it needs Accessibility.
- Ctrl+1 to Ctrl+9 (Cmd on a Mac) open the first to ninth row in view;
  while Ctrl (Cmd) is down, those rows show their number.
- An action list: Ctrl+K (Cmd+K), or → at the end of what is typed,
  lists what else the chosen row can do; typing narrows it and Enter
  runs one. A result offers these as `SearchResult.more`, the first of
  which is also Ctrl+Enter. What acts outside the bar is an
  `OutwardAction`, carried out by `lib/state/action_runner.dart` once
  the bar has gone
- A preview pane: Ctrl+P (Cmd+P) shows the chosen row at the right
  of the window, which keeps its size while the list narrows: a
  picture file as a picture, the start of a text file (16 KB, if it is
  UTF-8), what a folder holds, a clipboard entry in full and a note's
  whole text. It stays open from row to row, saying when a row has
  nothing to show, until Ctrl+P again or Esc; the bar opens without it.
  A file is read only once its row has stayed chosen 150 ms
  (`previewWait`), so rows passed over are not read. Some are never
  read: a file or folder that OneDrive or iCloud keeps only online
  (reading it would download it; see `lib/files/online_only.dart`), and
  anything that is not a file or folder, such as a named pipe or a
  device.
  `previewOf` in `lib/ui/preview.dart` decides what a row shows; a
  row's own `SearchResult.preview` text, such as a script item's
  `preview`, comes first.
- An app's action list: on Windows, for an app with a Start Menu
  shortcut (not one from the Store), Show install folder (where its
  shortcut points), Run as administrator, and Uninstall in Settings,
  which opens Installed apps; Watson removes nothing itself. On a Mac,
  Show in folder
- A note's action list: Copy note (the whole of its file as it is
  then; also Ctrl+Enter), Show in folder, and Delete note, which
  deletes the file for good once a second Enter confirms it
- A clipboard entry's action list: Copy (without pasting; Ctrl+Enter
  for text and pictures), Mark or Unmark (text and files; also
  Shift+Enter), Pin or Unpin, Delete from
  history (a second Enter; a picture's PNG goes with it), and for
  copied files, Paste as plain text, which pastes their paths (and is
  their Ctrl+Enter)
- An open window's action list: Minimise (also Ctrl+Enter), Move to
  next screen (with more than one), and Close window, which presses
  the window's own close button so unsaved work is still asked about
- Apps and files kept current by watching their folders, so a new one
  is found a second or two after it appears; looked through in full
  every half hour besides, and the files kept between launches
- The keywords of Watson's own lists (`cb`, `sn`, `sc`, `w`, `f`, `n`) can
  be changed in Settings, and no two things may share one
- Watson's own commands by name: Settings, Clipboard History,
  Snippets, Scenes, Reindex Apps and Files, Quit
- Fuzzy matching, ranked by match quality and then by use, which
  learns what each start of a query has meant: `c` can come to mean
  Calendar for one person and Chrome for another
- Results under headings, with what you open most under "Recent"
- Light and dark, following Windows
- Notification-area icon: click to show, right-click for Show,
  Settings and Quit
- Settings: start at sign-in, a hotkey you choose, rank by use, clear
  usage history, what the clipboard history keeps, theme, ten colour
  schemes and any number of your own
- Icons kept between launches
- Settings out to a file and in from one, from About
- A welcome on a new installation, in three steps: the hotkey, what
  to type, and the folders files are found in; About in Settings
  shows it again
- An installer for Windows, and updates from inside the app: it
  looks for a newer release, and installs one when told to

Not yet, in rough order:

1. macOS: built in CI and tried by a few people, not yet widely.
   Windows are listed by title once Watson is allowed under
   Accessibility (until then an app stands for its windows), and the
   tabs of Safari and the Chrome family are read by AppleScript, which
   macOS asks about once for each browser; Firefox offers no tabs.
   Its icon is drawn by `tool/mac_icon.py`. A release is signed with
   a Developer ID certificate and notarised (`tool/sign_mac.sh`)
2. Linux: built in CI, where the real app is run on a display nobody
   sees (`tool/linux_smoke.sh`) to check that it starts, shows itself,
   hides, answers its hotkey and hands over to a first copy. Nobody has
   yet used it on a desktop of their own. It is X11 throughout: the
   hotkey is a key grabbed on the root window, open windows are the
   window manager's own list, and a paste is a synthetic Ctrl+V. Under
   Wayland it runs through XWayland, where the hotkey cannot be
   claimed (a shortcut of the desktop's that runs `watson` shows the
   bar instead), only X11 windows are listed, and a paste reaches only
   X11 apps. There is no icon in the panel, no browser tabs, and a
   paste into a terminal needs Ctrl+Shift+V by hand. It is a folder in
   a `.tar.gz`, and a `.deb` that CI installs and runs the same checks
   on. No Flatpak: its sandbox keeps a launcher from the host's apps,
   files, hotkey and windows

## Installing and updating

`tool\package.ps1` builds `build\installer\Watson-<version>-setup.exe`
with Inno Setup 6 (`winget install JRSoftware.InnoSetup`) and, beside
it, `watson-update.json`. The installer is for the current user and
asks for no administrator; it puts Watson in
`%LOCALAPPDATA%\Programs\Watson` and leaves the data folder alone
when it is removed.

Watson looks for a newer release when it starts and twice a day after,
unless that is switched off in Settings under About. It reads
`watson-update.json` from the newest release on GitHub, and offers a
version newer than its own there and as "Update Watson" in the bar.
Nothing is installed until you say so. The installer is taken only
from this repository's releases, must hash to what the manifest says,
must be signed by whoever signed the Watson that is running (on
Windows and the Mac, where a release is signed; a copy built by hand
is signed by nobody and does not ask), and is run without its pages; it waits for Watson to close, replaces
it and opens the new one.

On the Mac the download is a zip of the app. Watson unpacks it beside
itself, and once it has closed the new app is put where the old one
was, under the same name, and opened; if the new one will not go in,
the old one is put back. Watson must be somewhere it can write to, such
as Applications, and not still where it was downloaded to. A signed
build is the same app to macOS from one version to the next, so
Accessibility is asked for once; the versions before signing, and the
first signed one after them, are each taken for a different app.

On Linux the download is a `.tar.gz` holding one folder, `watson`.
The folder Watson runs from is replaced by it in the same way, and
Watson started again. That folder must be Watson's alone and somewhere
it can write to.

The `.deb` (`tool/package_linux.sh` makes both) puts the same folder in
`/opt/watson`, which only the package manager may change, with a file
called `packaged` in it. A copy that finds that file does not fetch
anything: "Update Watson" opens the page of the release, where the new
`.deb` is. The package and its command are `watson-launcher`, because
Debian has another `watson`.

The manifest names a download for each platform:

```json
{
  "version": "2.1.0",
  "notes": "https://github.com/William-Long-II/watson/releases/tag/v2.1.0",
  "platforms": {
    "windows-x64": { "url": "https://github.com/…/Watson-2.1.0-setup.exe", "sha256": "…" },
    "macos": { "url": "https://github.com/…/Watson-2.1.0-macos.zip", "sha256": "…" },
    "linux-x64": { "url": "https://github.com/…/Watson-2.1.0-linux-x64.tar.gz", "sha256": "…" }
  }
}
```

To release: raise the version in `pubspec.yaml` and `lib/version.dart`,
then run the "Release (Flutter app)" workflow. It tests, builds, signs
`watson.exe` and the installer with Azure Artifact Signing, builds and
signs and notarises the Mac app and zips it, builds, smoke-tests and packs the
Linux folder and `.deb`, and makes a draft release with the installer,
the zip, the `.tar.gz`, the `.deb` and the manifest; publishing the draft is what makes it
the newest. What the workflow needs set up is written at its top.

## Script commands

A script command gives a keyword to a script of your own. Typing the
keyword, a space and some words runs the script and lists what it
prints. Add one in Settings under Scripts. There are [example
scripts](../examples/scripts/README.md) to start from, in Python, Node.js,
PowerShell and sh, with how to add them.

A script that does something rather than lists something, such as
turning the lights off, can be set in Settings to run only when Enter
is pressed. Typing its keyword then offers to run it with the words
typed, and Enter runs it once. It may take up to a minute, and is not
stopped by typing on or by the bar closing; typing the same words
again while it runs shows it running rather than start it twice. If
it prints nothing, the bar closes when it ends, unless Settings or
another page is open in it; if it prints items, they are listed as any
script's are, while the same words are still typed. It must print
nothing or the JSON below: one that prints a line such as `lights are
off` has worked, but is said to have failed.

The words are the script's last argument and are also in
`WATSON_QUERY`. On Windows a batch file, or anything else `cmd` has to
start, gets them in `WATSON_QUERY` alone, because `cmd` would read
them as part of its command. It runs in its own folder, with nothing on stdin, and
is ended after five seconds, or a minute if it runs on Enter; on
Windows, what it started is ended with it. It is started by `python`, `node`,
`ruby`, `sh` or `powershell -File` according to its extension, by the
program given in Settings if there is one, and otherwise as a program
itself. It runs as you and is not sandboxed: add only scripts you
trust.

It prints one JSON object, or the list of items alone:

```json
{
  "version": 2,
  "items": [
    {
      "id": "london",
      "title": "London: 14 degrees, light rain",
      "subtitle": "Enter opens the forecast",
      "actions": [
        { "type": "open_url", "url": "https://example.com/london" },
        { "type": "copy_clipboard", "content": "14", "label": "Copy degrees" }
      ]
    }
  ]
}
```

Only `title` is required. An action is one of `open_url` (`url`: http,
https or mailto), `copy_clipboard` (`content`) or `open_file` (`path`,
where `~` is your home folder), and may give a `label`, the name its
action list shows in place of Open or Copy. `actions` lists what can
be done with the item: Enter does the first, and the rest are in its
action list (Ctrl+K, or Cmd+K on a Mac). Version 1 output, with a
single `action` in place of the list, is still read. An item may give
both, and this Watson uses `actions`; but Watson 2.5.0 and older refuse
version 2 output whole, so for them to use `action` the script must say
`"version": 1`, leave `version` out or print the list alone. This
Watson reads `actions` in all three. With neither, Enter copies the title.
`icon` is shown in place of the Scripts icon: one character, such as
an emoji (`"🌧"`); a picture (`.png`, `.jpg`, `.jpeg`, `.gif`,
`.webp`, `.bmp` or `.ico`), drawn as it is; or any other file, folder
or app, shown by the icon the system gives it. A path may start with
`~`, and one that is not whole starts from the script's folder. An
icon given in Settings is shown by every row that gives none, and by
the row that offers the script. A picture that is missing or cannot be
read, or a file the system has no icon for, shows the Scripts icon;
the row is still shown and works.
A picture is kept in memory once drawn, so give a changed picture a
new name rather than writing over the old one.
`preview` is text the preview pane (Ctrl+P, or Cmd+P on a Mac) shows
for the item, such as a whole message or file; lines are kept, and the
pane shows as much of the start as it holds. An item without it has
nothing to preview.
A script slower than a keystroke may instead print one item per line,
each line an object such as the items above, and each is listed as it
arrives:

```text
{"title": "London: 14 degrees, light rain", "icon": "🌧"}
{"title": "Paris: 17 degrees, sunny"}
```

Watson reads output this way when its first line that is not blank
is an item, with a `title` and no `items`, on its own; anything else
is read as one document, set out over as many lines as it likes. While you type on,
the rows already shown stay, marked as waiting, until the run for the new
words prints its first item: Enter, the number keys and the action
list do nothing on them, as they are for the words typed before. A run
for words no longer typed is ended. Flush output after each line
(Python's `print(..., flush=True)`), or it may arrive all at once.
At most 50 items are shown, and fields Watson does not know are passed
over. Printing nothing means nothing was found, or for a script run
on Enter that it is done. A script that fails,
runs too long or prints something else gets one row saying so, and
Enter on it copies the whole message. One printing a line at a time
that runs too long keeps the first 49 rows it printed, with that row
last.
