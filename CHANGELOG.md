# Changelog

All notable changes to Watson will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- **Quicklinks (#188)** - A web search may now be an address with no
  `{query}` in it, such as your inbox. Its keyword alone opens the
  page. Add one in Settings, Web searches, as any other search.

### Fixed

- **A clipboard history that cannot be read is set aside, not written
  over (#229)** - It started empty and the next copy replaced it,
  pinned entries and their pictures too. It now goes to
  `clipboard.json.unreadable`, as the settings already did, and its
  pictures are kept while it is there. Usage counts that cannot be read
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
