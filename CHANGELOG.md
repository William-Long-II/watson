# Changelog

All notable changes to Watson will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- **Snippets that expand as you type (#172)** - On Windows, turn on
  "Expand snippets as you type them" under Snippets in Settings, and
  typing `;` and a snippet's keyword in any app, such as `;sig`,
  replaces it with the snippet, its date, time and clipboard filled
  in. It is off until you turn it on, on each computer. The prefix
  can be changed. Password boxes and other secure fields are left
  alone, and only the last few characters typed are kept, in memory,
  to match a keyword. macOS and Linux follow.

### Fixed

- **Symbols chosen only by you (#307)** - With the web search turned
  off, a word typed without `:` that finds only symbols starts with
  none chosen, so Enter pastes nothing until you press Down or point
  at one. When the list changes while the bar is open, a symbol no
  longer becomes chosen by moving into the place of a window that
  closed, and a symbol you chose stays chosen when files found later
  are listed above it. A screen reader says "1 result" for one row.

## [2.9.0] - 2026-12-28

### Added

- **Emoji and symbols (#190)** - `:` and a name, such as `:smile`,
  `:thumbs up` or `:euro`, lists matching emoji and symbols, the one
  named first; a closing colon, as in `:heart:`, changes nothing. A
  word typed without `:`, such as `arrow`, `euro` or `clock`, lists at
  most eight symbols, always under everything else and the web search,
  so Enter does what it did before. Enter pastes the one chosen into
  the app you were in, and an emoji pasted often comes first. The 1,898
  emoji and 475 symbols are bundled (about 100 KB) and read once. Skin tones,
  emoji newer than Emoji 15.1 and names in other languages are not
  listed yet.
- **Scenes that start by themselves (#178)** - A scene can be given a
  time and the days it starts on. Nothing starts until "Let scenes
  start by themselves on this computer" is turned on under Scenes in
  Settings, on that computer: the times sync with the scenes, the
  switch does not. Each start is told in a notification, which opens
  the scene in the bar when clicked. A scene due while the computer is
  asleep, its screen locked or Watson closed starts once you are back
  if that is within 30 minutes; later, it is missed, and Settings says
  so under the scene. A time is run once however often it comes round,
  and not for a scene started in the last 15 minutes.
- **Scenes that start as a screen connects (#178)** - A scene can also
  be given a screen, chosen from those connected, and starts when that
  screen is connected again: once it has stayed connected 5 seconds,
  when Watson starts if it came while Watson was closed, or when the
  computer wakes if it came while asleep. A screen that blinks off and
  on as the computer sleeps does not count. One connected while the
  screen is locked starts the scene on unlocking, within 30 minutes.
  The same monitor is known on each computer and system by its maker,
  product and serial number; the laptop's own screen is not offered.

## [2.8.0] - 2026-12-27

### Added

- **Ask an AI (#192)** - Type `ai`, a space and a question, then
  Enter: the answer comes into the bar as it is written, to paste,
  copy or keep in a note. It is off until you turn it on under Ask an
  AI in Settings and add your own key for Anthropic, OpenAI or Google.
  Nothing is sent as you type, and only the question goes, with a
  short instruction to answer briefly. The key is kept in the
  computer's own safe store (Credential Manager, the Keychain, or
  GNOME Keyring or KWallet), never in Watson's files, and is not
  carried to other computers; the switch is set on each computer.
- **Scenes place their windows (#176)** - A line of a scene can end
  with `@ left`, `@ right`, `@ full` or `@ centre`, and `screen 2` or
  another number to choose a screen, counted left to right. When the
  scene runs, Watson waits up to 15 seconds for that line's window and
  puts it there; a screen that is not connected means the main one.
  Only a window of the app that opens the line is moved: a line whose
  app the computer will not name, such as some pictures on Windows,
  opens where it would. A Mac needs Accessibility allowed for Watson,
  as for snapping windows, and the Scenes page says so until it is.
  On Linux, windows of apps running natively on Wayland are not moved.
  An older Watson given such a scene, by import, skips the lines with
  a place.
- **Close a scene (#177)** - Once a scene has run, its action list
  (Ctrl+K, Cmd+K on a Mac) has Close, which closes the windows that run
  opened, the way their close buttons do, so an app with unsaved work
  asks first. Windows that were open before the scene are left alone,
  and so is a browser window with more than one tab, and any window of
  Arc, Zen, LibreWolf, Waterfox, Floorp or your default browser if
  Watson does not read its tabs. Another browser whose tabs Watson
  does not read still has its windows closed. The bar says what was
  closed, what is still open and what was left alone. Watson
  remembers what a scene opened until it quits. A Mac closes the windows but does not quit the apps.
- **Same settings on each computer (#193)** - Under About in Settings,
  pick a folder that OneDrive, iCloud Drive or Dropbox keeps in step,
  on each computer, and Watson keeps its settings the same on all of
  them. Whatever was changed last wins, setting by setting; the AI
  service and its model count as one, so a model never ends up with
  another service. Scripts,
  the folders files and notes are found in, the clipboard history and
  its switches, notes and browser history stay on each computer.

### Fixed

- **What clipboard history skips is shown whole (#287)** - In Settings,
  the line under "Keep clipboard history" was cut off after two lines,
  so the part saying which copies are skipped never showed. It now
  shows in full under the row.

## [2.7.0] - 2026-12-27

### Added

- **System controls (#191)** - Mute Sound, Unmute Sound, Volume Up and
  Down, Brightness Up and Down, Dark Mode and Light Mode are found by
  name beside the system commands, and `volume 40` or `brightness 70`
  sets a level outright. Typing an output's name, such as
  `headphones`, or `sound` for all of them, chooses where sound plays.
  On a desktop PC brightness reaches only screens that answer over
  DDC/CI, and on a Mac only its own screen.
- **Bookmarks and browser history (#187)** - Bookmarks from Chrome,
  Edge, Brave, Vivaldi, Opera and Firefox are found by name among apps
  and files, from every profile. Type `h` and a space to list the pages
  you visited lately, the latest first, or `h` and a word to find one.
  They are read from the browsers' own files on your computer and
  nothing is sent anywhere. Either can be turned off under Browsers in
  Settings. Safari is not read.

### Fixed

- **Unpin asks before it deletes a clipboard entry (#281)** - Unpinning
  an entry copied more than a month ago, or one with a hundred newer
  entries (twenty newer pictures) after it, deleted it at once with no
  way back. Unpin now asks for a second Enter first, as Delete does,
  and the entry stays pinned unless you press it.
- **A script stopped on Windows is ended at once (#270)** - Ending a
  script that ran too long, or was no longer wanted, together with what
  it started, could take seconds on a busy PC, and that went on running
  all that time. It now takes a moment.
- **Apple's password apps are known in every language (#273)** - On a
  Mac not set to English, Passwords and Keychain Access go by
  translated names, so copies made in them could be recorded. The
  clipboard history now knows an app by its bundle identifier as well
  as its name, and leaves them out whatever the language.
- **Everything leaves out what the file walk leaves out (#275)** -
  Files found through Everything now skip the same names as the walk
  and Spotlight: `.tmp` files, `thumbs.db`, `__pycache__` folders and
  names starting with `.`, `$` or `~`, and anything inside such a
  folder.
- **`m³` is understood as Watson writes it (#283)** - "5 m³ to l" got
  no answer, though "5 m3 to l" did and Watson shows `m³` in its own
  answers, so pasting one back in failed.
- **Moving a file to the bin does not raise it (#283)** - A file moved
  to the bin counted as used, so it ranked higher until its folder was
  read again.
- **Megabits are not taken for megabytes (#274)** - "100 Mb to MB"
  answered 100 MB, though Mb is megabits, an eighth as much. Kb, Mb,
  Gb, Tb and Pb, and Kib to Pib, now get no answer rather than a wrong
  one. Written all in lower case, as in "100 mb to kb", they are still
  read as bytes.
- **Never recorded from says what it cannot see on Linux (#282)** - On
  Linux, Watson learns which app a copy came from through X11, so an
  app running natively on Wayland is not named and "Never recorded
  from" cannot skip it. Settings now says so there. Apps under XWayland
  are still recognised.

## [2.6.0] - 2026-12-25

### Added

- **A preview pane (#189)** - Ctrl+P (Cmd+P on a Mac) shows the chosen
  row at the right of the window: a picture file as a picture, the
  start of a text file, what a folder holds, a clipboard entry in full
  or a note's whole text. The list narrows to make room and the window
  keeps its size. Ctrl+P again, or Esc, puts it away. A file is read
  only once its row has stayed chosen a moment (#263), so rows passed
  over are not, and never when OneDrive or iCloud keeps it only online,
  as reading it would download it, nor when it is a named pipe or a
  device rather than a file or folder.
- **Preview text from a script (#182)** - A script's item may give
  `preview` text, which the preview pane shows for its row: a whole
  message, a file's text or anything longer than a row holds.
- **Example scripts (#185)** - Seven short scripts to add as they are
  or start from, in `examples/scripts`: new IDs, emoji by name, the
  time in a city, Base64 both ways, new passwords, a to-do list that
  runs on Enter, and a file finder that lists each file as it finds
  it, in Python, Node.js, PowerShell and sh. Settings, Scripts links to
  them and says how to add them.
- **Diagnostics for a bug report (#197)** - About in Settings writes
  `watson-diagnostics.json` to a folder you choose: the version, the
  system, what Watson already says is wrong (a file it could not read,
  an update that failed, a hotkey another app holds), whether the file
  finder is answering, and the settings, less scripts, snippets' text,
  what scenes open (only whether each is a file, a link or an app),
  web searches' addresses (only the host, and whether it takes words)
  and the apps never recorded from. It is plain text, to read before it
  goes anywhere; Watson sends nothing.
- **Icons on a script's items (#181)** - An item a script prints may
  give an `icon`: an emoji, a picture, or a file, folder or app whose
  own icon is shown. A script may also be given an icon in Settings,
  shown by its rows that give none. A missing or broken icon shows the
  usual Scripts icon.
- **Scripts that run on Enter (#183)** - A script may be set in
  Settings to run once, when Enter is pressed, rather than as you
  type: for one that does something rather than lists something. It
  may take up to a minute. If it prints nothing, the bar closes when
  it is done.
- **Results that keep coming (#184)** - A script may print one item
  per line, and each is listed as it arrives, for a script slower than
  a keystroke. While you type on, the rows already shown stay until the
  new words have rows of their own. One JSON document still works.
  A script stopped for running too long keeps the rows it had printed,
  with a last row saying it was stopped (#258).
- **Quicklinks (#188)** - A web search may now be an address with no
  `{query}` in it, such as your inbox. Its keyword alone opens the
  page, so it cannot share a keyword with a scene or a snippet. Add
  one in Settings, Web searches, as any other search.
- **Snippet fields that ask (#173)** - `{input:Name}` in a snippet asks
  for Name in the bar before it is pasted; Enter goes on to the next
  field, and a name used twice is asked once. Escape partway pastes
  nothing and goes back to what found the snippet.
- **Search inside notes (#174)** - `n` and words now lists the notes
  that say them anywhere, not only in the title, and shows the line
  that matched. Notes with the words in their title come first.
- **Several actions on a script's row (#180)** - A script may give an
  item `actions`, a list: Enter does the first and the rest are in the
  row's action list, each with the `label` the script gives it. This is
  version 2 of what a script prints; version 1, with one `action`, still
  works. See Script commands in the README.

### Fixed

- **Long titles and long action names stay in their place (#252)** - A
  very long title now ends in "…" on one line instead of running past
  its row. Key hints at the foot of the window that do not fit are left
  out whole, the least needed first, so what Esc does and the preview
  key stay readable however long a script names its actions.
- **A script that cuts an emoji in half** - A title or subtitle a
  script cut in the middle of an emoji, as JavaScript's `slice` can,
  stopped its row being drawn. The half now shows as `�`, in preview
  text too.
- **A long line with an emoji at its cut is drawn** - A clipboard
  entry, snippet, scene or script error long enough to be cut for its
  row, with an emoji where it was cut, stopped that row being drawn.
  The emoji is now left out whole.
- **A script ended on Windows ends what it started (#183)** - A batch
  file that ran too long, or was no longer wanted, was ended, but a
  program it had started went on running.

## [2.5.0] - 2026-12-24

### Added

- **An action list for the chosen row (#140)** - Ctrl+K (Cmd+K), or
  Right at the end of what is typed, lists what else the row can do;
  Ctrl+Enter runs the first of them. What cannot be taken back asks
  for a second Enter.
  - Files: show in folder, open with another app (Windows and Mac),
    copy the path or the file, show properties, or move to the bin.
  - Apps: on Windows, show the install folder, run as administrator,
    or open Installed apps, to uninstall it; on a Mac, show in folder.
  - Windows: minimise, move to the next screen, or close.
  - Clipboard: copy without pasting, delete, or pin; a text or files
    entry can be marked, and copied files pasted as their paths.
  - Notes: copy, show in folder, or delete.
- **The bar learns what each start of a query means to you (#148)** -
  Open Calendar after typing `cal`, and `c` comes to mean Calendar,
  even if Chrome is opened more often. Only up to four letters of the
  first word are kept, never what follows a keyword.
- **Tab completes a keyword, and walks into folders (#149)** - On a row
  that opens a list, Tab puts its keyword in the bar (`cb `, `f `,
  `sn `); on a folder, for the folders chosen in Settings, it lists
  what is inside, and Shift+Tab or Backspace over the last slash goes
  back up.
- **Ctrl+1 to Ctrl+9 open a row in view (#150)** - Cmd on a Mac. While
  the key is held, the rows show their numbers.
- **Up on an empty bar puts back what was typed before (#151)** - The
  last twenty queries that opened something, in memory only.
- **Lock, sleep, restart, shut down, sign out and empty the bin
  (#153)** - Found by name among Watson's commands. Those that cannot
  be taken back ask first, and are never put under Recent.
- **Snap the window the bar was opened over (#154)** - Left Half,
  Right Half, Maximise Window, Centre Window and Next Screen.
- **Currencies at the day's rates (#155)** - `100 USD to EUR`,
  `€20 in gbp`: the currencies in the European Central Bank's daily
  rates, which are fetched at most once a day, and only once a whole
  conversion has been typed. The answer says which day's rates it
  used. It can be turned off in Settings, under Search.
- **More units (#157)** - Pressure, energy, sizes counted in 1024s (KiB to PiB),
  and times from nanoseconds to years.
- **Dates in the calculator (#158)** - `today + 45d`,
  `days until 2027-03-01`, `2027-03-01 - today`,
  `weekday of 2027-01-01`; a date alone shows its weekday.
- **Time zones in the calculator (#159)** - `time in Tokyo`,
  `3pm PST in London`, `now in utc+5:30`.
- **Number bases in the calculator (#160)** - `0xFF`, `0b1010` and
  `0o17` in sums, and `255 in hex`, `10 in binary`, `0xff in decimal`.
- **The last answer in the calculator (#161)** - `ans` is the last
  number copied from it, and a sum that starts with `*`, `/`, `+`, `^`
  or `mod` carries on from it.
- **Everything finds files on Windows (#163)** - While Everything
  (voidtools) is running, `f` finds files on every disk through it,
  alongside the chosen folders, which still cover what Everything
  leaves out, such as network drives. Settings, under Files, says whether it is answering.
- **Spotlight finds files on the Mac (#164)** - `f` finds files across
  the home folder through Spotlight, alongside the chosen folders.
- **Search by kind of file (#165)** - `f report .pdf` finds only PDFs,
  `f .pdf .docx` either kind, and `f folder: report` only folders.
- **`f` alone lists the files opened lately (#166)** - Newest first,
  from the system's own record of them.
- **Pinned clipboard entries (#168)** - Pin from the entry's action
  list: it is listed first, and kept past the history's limits, its
  expiry and Empty, until it is unpinned.
- **Paste several clipboard entries at once (#169)** - In `cb`,
  Shift+Enter marks a text or files entry; Enter then pastes all those marked, one
  per line, in the order they were marked.
- **Apps whose copies are never recorded (#170)** - Settings, under
  Clipboard: copies made in the apps listed, which start with the
  common password managers, are not kept in the history.

### Changed

- **KB to PB now count in 1000s (#157)** - As drives are sold, so
  `1 gb to mb` is 1000, not 1024. KiB to PiB count in 1024s, which is
  what Explorer calls KB.
- **A number that fits a date is read as one (#158)** - `3/4/2026` is
  now a date, where it used to be a division, and so is `2026-12-08`. The answer writes the month
  out, so a wrong reading shows.
- **Up on an empty bar no longer wraps to the last row (#151)** - Once
  something has been opened, it puts back the query before instead.
  Down still moves the highlight.

### Fixed

- **A clipboard history that cannot be read is set aside, not written
  over (#229)** - It started empty and the next copy replaced it. It
  now goes to `clipboard.json.unreadable`, as the settings already
  did, and its pictures are kept while it is there. Usage counts that cannot be read
  go to `usage.json.unreadable`, no longer `.corrupt`.
- **Wikipedia's keyword is `wiki` (#225)** - It was `w`, which lists
  open windows, so Wikipedia could not be searched by its keyword.
  Searches already saved are kept as they are. If yours still has `w`,
  move Wikipedia to `wiki` in Settings, Web searches: remove it, and add
  it again with the keyword `wiki` and the address
  `https://en.wikipedia.org/w/index.php?search={query}`. Restore is not
  the way, since it also takes away the searches you added.

## [2.4.5] - 2026-12-07

### Fixed

- **Updating installs the newest release, not the one found earlier
  (#138)** - A copy that had found an update held on to it, so with a
  newer one out since, updating took two steps. Installing now asks
  again first, and a waiting update no longer stops the twelve-hourly
  look.

## [2.4.4] - 2026-12-07

### Fixed

- **A script that leaves something running is not waited on (#136)** -
  A batch file that started another program kept the bar on "Running…"
  until that program ended. What the script printed before it ended
  is now all that is waited for.
- **A script's rows arrive when a space is typed after the words
  (#136)** - They were held back as an answer to other words, and the
  row went on saying the script was running.
- **A script nobody is waiting for is stopped (#136)** - Typing
  something else used to leave it running to its time limit.
- **On Windows, the bar is the right size on a screen of another
  scale (#136)** - Opened on a second screen scaled differently from
  the last, it could come up resized.
- **On Windows, Quit closes Watson after answering, not while (#136)**
- **The installer ends a running copy in a folder with an apostrophe
  in its name (#136)**

### Added

- **A screen reader is told which row is chosen (#136)** - As results
  change and as the arrows move, the row's name and its place are
  announced; the keyboard stays in the field, so nothing said it.

### Changed

- **Watson 1's history is in a file of its own (#136)** -
  [CHANGELOG-1.md](CHANGELOG-1.md).
- **More is asked of the code (#136)** - Futures and streams let go of
  by mistake are now refused by the analyzer.

## [2.4.3] - 2026-12-06

### Fixed

- **On a Mac, a window chosen from the bar keeps the keyboard (#134)** -
  It was handed straight back to the app the bar was opened over. The
  same happened on clicking another app while the bar was up.
- **On a Mac, a window chosen as the list is asked for again is still
  the one named (#134)** - Windows were told apart by their place in
  the list, which could change under the choice.
- **On Linux, reading icons no longer holds the bar still (#134)** -
  They are read a few at a time, between keys and drawing.
- **On Linux, a file with a comma in its path is shown in its folder
  (#134)**
- **Words for this desktop (#134)** - Macs are told of Cmd, Option and
  Finder, and nobody but Windows of the Start Menu and File Explorer.
  The README lists the keys for each.

### Changed

- **Less is read and kept (#134)** - A look for files reads only the
  icons not yet seen, not every one again. What has not been opened
  for a year is forgotten, and an update's installer is removed when
  the next is fetched.
- **All the tests run on macOS and Linux too (#134)**

## [2.4.2] - 2026-12-06

### Fixed

- **Looks for apps and files no longer overlap (#132)** - Asked for
  while one was under way, a second used to start beside it, and a file
  made meanwhile could be missed until the next. One now runs at a
  time, and once more after if it was asked for. A look that fails no
  longer leaves the bar saying it is still looking.
- **An update that fails in a way nobody planned for can be tried
  again (#132)** - A full disk or a file held by another program used
  to leave it looking or fetching until Watson was restarted.
- **A note its folder refused is written when the note is next left
  (#132)** - It used to be taken as saved, and was lost when Watson
  closed.
- **One icon that cannot be read no longer stops the rest (#132)**
- **Nothing is pasted when the copy before it could not be made
  (#132)** - On Windows, while another app held the clipboard, choosing
  a picture or files from the history pasted whatever was there before.
  Watson now waits a little longer for the clipboard, and pastes
  nothing if it cannot have it.

### Changed

- **Clipboard history is kept for 30 days, and removed when it is
  turned off (#132)** - What was copied used to stay on disk for good,
  and stayed there with the history switched off. On macOS and Linux
  the data folder is now the user's alone.
- **The release build gives less away (#132)** - Only the job that
  signs and drafts a release may write one or ask for a signing token,
  the actions it runs are named by commit, and packages are the ones
  in the lock file.

## [2.4.1] - 2026-12-06

### Fixed

- **Settings that cannot be read are no longer lost (#130)** - A
  `settings.json` that was cut short or was not settings used to be
  replaced by the defaults at the next change, taking snippets, scenes,
  scripts and web searches with it. It is now set aside as
  `settings.json.unreadable`, and Settings says so under About. A file
  another program is holding is not written over.
- **An update must be signed by the makers of the Watson that is
  running (#130)** - On Windows and the Mac the updater checked a
  download only against a hash published beside it. It now also
  refuses an installer or app that is not signed by whoever signed the
  copy in use.
- **Words typed for a batch-file script cannot run another command
  (#130)** - On Windows they were handed to `cmd` as part of its
  command, where an `&` starts a second one. A batch file now gets
  them in `WATSON_QUERY` only, and no longer as `%1`.

### Changed

- **Importing a settings file no longer brings in its scripts (#130)** -
  A script is a program that runs as its keyword is typed, so a file
  from somewhere else cannot add one. Watson says how many it left out.

## [2.4.0] - 2026-12-06

### Added

- **The Mac app is signed and notarised (#128)** - macOS opens it from
  a download without a right-click and Open, and no longer asks again
  for Accessibility after each update; it asks once more for the first
  signed version.

- **A `.deb` for Linux (#31)** - For Ubuntu 24.04, Debian 13 and newer:
  it puts Watson in the desktop's menu and on the path as
  `watson-launcher`. A copy installed this way says when there is a
  newer version and opens its page, since only the package manager may
  replace it. The release build installs the package and runs the same
  checks on it as on the folder.

## [2.3.1] - 2026-12-06

### Changed

- **A long list of files no longer slows typing (#124)** - A search
  used to look through every file between one key and the next, up to
  20 ms with the 100,000 the index may hold. A list of more than
  20,000 is now looked through a part at a time: apps and commands
  are listed at once, files join them when they are found, and typing
  is held up 5 ms at most. Measured up to 500,000 files.

## [2.3.0] - 2026-12-06

### Changed

- **Starting Watson again shows the bar (#118)** - On Windows a second
  copy used to exit with nothing to see, which read as Watson not
  starting. It now has the copy already running show its bar, as on
  Linux. On macOS, opening Watson again from Finder does the same.

### Fixed

- **A window that has stopped drawing no longer stays that way (#119,
  Windows)** - While its window is up, Watson checks every few seconds
  that what it draws still reaches the screen. When two checks in a row
  fail, as when the graphics driver stops answering, it starts itself
  afresh, about twelve seconds after the freeze, and shows the bar
  again unless you had already clicked away from it.

## [2.2.0] - 2026-12-06

### Changed

- **Apps and files are kept current (#116)** - A newly installed app
  used to be missing until Watson was restarted, and a new file until
  the bar was opened more than five minutes after the last look. Now
  the folders are watched: an app or a file appears a second or two
  after it does on disk, with no look through everything. What was
  found is kept between runs, so files are there as soon as Watson
  starts. Everything is still looked through in full every half hour,
  in the background, for what watching missed. On Linux folders below
  the chosen ones cannot be watched, and files are looked for as the
  bar opens, as before.

### Added

- **Reindex Apps and Files** - A command in the bar, and "Look again"
  beside the count of apps in Settings, for when something is missing.
- Settings says when there are more files than Watson keeps.

## [2.1.0] - 2026-12-05

### Added
- **A welcome on a new installation (#21)** - Watson opens itself the
  first time, on three steps: the hotkey, with the means to change it;
  what to type; and the folders files are found in. Someone who
  already has settings is not shown it, and About in Settings shows it
  again.

- **Settings to a file and back (#33)** - About in Settings writes
  everything in Settings to `watson-settings.json`, and reads one in,
  to carry settings to another computer. Folders that are not there
  are left out, and a hotkey another app holds is not taken.

- **Colours of your own (#23)** - "New" under Appearance copies the
  colours in use into a scheme you can name and edit: background,
  text, border, selected row and accent, each as `#RRGGBB`. The window
  shows each change as it is typed, and what is not a colour is said
  to be so and is not kept.

- **Linux, as a preview (#31)** - Watson runs on Linux under X11, as a folder in a
  `.tar.gz` that updates itself like the other two. It has been run
  only by automated tests, on no desktop of anyone's; expect rough
  edges. Under Wayland the hotkey cannot be claimed; a desktop
  shortcut that runs `watson` shows the bar instead.

### Fixed

- **A Watson that had stopped answering could not be quit or restarted
  (Windows)** - When the graphics driver stopped answering, the window
  froze, Quit left Watson running where it could not be seen, and
  starting it again did nothing. Quit now ends Watson within three
  seconds whatever the driver does, and starting Watson replaces a copy
  that no longer answers.

## [2.0.2] - 2026-12-04

### Changed
- **Watson's own icon on the Mac** - The app has the W mark in the
  Dock and Finder in place of Flutter's icon, and the menu bar shows a
  W where the magnifying glass was.

## [2.0.1] - 2026-12-03

### Changed
- **A web keyword answers on the space (#106)** - Typing `gh ` now
  shows "Search GitHub" alone, before any word is typed, and Enter on
  it opens the site. A keyword shared with one of Watson's own lists,
  as `w` is, still opens the list.

## [2.0.0] - 2026-12-03

Watson 2 is a new app, rewritten in Flutter, for Windows and macOS. It
is installed beside Watson 1 rather than over it, and does not bring
Watson 1's settings or history across. Watson 1 does not find it by
looking for updates: install it from the release page, then remove
Watson 1.

### Added
- Apps, files and folders by name, with every keystroke answered
  from memory.
- Open windows and browser tabs under `w`.
- Web searches by keyword, clipboard history (`cb`), snippets (`sn`),
  notes (`n`), arithmetic and unit conversion.
- Scenes (`sc`): each line names an app, a path or an address, and
  Settings shows what each line will open before it is saved.
- Script commands: a keyword runs a script and lists what it prints.
- The keywords of Watson's own lists can be changed.
- A Windows installer for the current user, signed, and updates from
  inside the app on both Windows and macOS.
- macOS: the first Mac build. Window titles need Accessibility, and
  browser tabs are read from Safari and the Chrome family.

### Not in 2.0.0
- System commands (`>`), window management, the captures list (`cap`)
  and `scene save` from Watson 1.
- A Mac build signed and notarised by Apple.
- Linux.

## Watson 1, never released

### Added
- **`scene save <name>` (#74)** - Type `scene save Start Work` and press Enter to turn the apps you have open right now into a Scene. Each open app that matches an installed app becomes a launch step, in window order; the row previews which apps will be captured before you press Enter. Saving over an existing Scene's name replaces its steps and keeps its icon and delay. The result (and any windows that couldn't be matched to an installed app) lands in the notifications drawer. Browser URLs are not captured, because tab lists only expose titles; add Open URL steps under Settings → Scenes. On Linux Wayland compositors other than wlroots, open windows can't be listed, so `scene save` explains that instead of saving.

## Watson 1

Watson 2 is a new app. What changed in Watson 1, up to 1.8.0, is in
[CHANGELOG-1.md](CHANGELOG-1.md).
