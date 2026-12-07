# Changelog

All notable changes to Watson will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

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

## [1.8.0] - 2026-10-04

### Added
- **Script commands** - Bind a keyword to your own script in Settings → Script Commands. Typing `<keyword> <query>` runs the script with the query and shows its JSON output as results, with per-row icons and open-URL / copy / open-file actions. The output contract is documented in the README (WAT-501, WAT-502).
- **Scenes (#74)** - A Scene is a named, ordered list of steps (launch app, open URL, focus window, run system command) that runs with one Enter. Create, edit, reorder, run and delete Scenes under Settings → Scenes; type the Scene's name (e.g. "start work") in the launcher and press Enter to run it. Steps run in order with a configurable delay (default 200 ms); a failing step doesn't stop the rest and the failures land in the notifications drawer. Scenes are stored in SQLite (migration 007) and survive restarts. Focus-window steps match by app name + title text rather than a window handle, so they keep working across sessions. Linux: focus-window steps work on X11 and wlroots Wayland; on other Wayland compositors they fail and are reported in the notification while the rest of the Scene runs.
- **Snippet variables** - Snippet expansions can now include `{clipboard}` (current clipboard text), `{date}` and `{time}` (local date/time, with an optional strftime format such as `{date:%d/%m/%Y}`), and `{input:Prompt}`, which asks for a value in the launcher before pasting. Unknown or malformed `{...}` text is pasted unchanged, so existing snippets with literal braces keep working.
- **Captures route (`cap`)** - Type `cap` (or `captures`) to see your most recent notes, snippets and clipboard entries in one list, or `cap <word>` to search across all three at once. Selecting a result does what it always did for that kind: opens the note, pastes the snippet, or copies the clipboard entry.

### Fixed
- **Light mode glass surface** - The dark glass treatment (hex texture, amber glow, dark gradient) no longer leaks into Light mode. Both themes now draw the launcher surface from theme tokens, so Light mode gets its own warm, light base.
- **Window reopening too tall after launching an app** - Launching an app from results left the window at its results-mode height, so the next Alt+Space opened with a band of empty space under Quick Tips. The window now shrinks back to the empty-state size before hiding.

### Technical
- Search is now built on a `ResultProvider` registry: every source (apps, snippets, windows, browser tabs, calculator, system commands, notes, files) is a provider the dispatcher loops over, instead of hand-wired branches.
- `execute_action` is split into per-action handlers, and the four panel-visibility flags in the frontend store collapse into a single `PanelHost` / `currentPanel`.
- Notes, snippets and clipboard entries share a `Capture` trait, which the `cap` route is built on.


## [1.7.0] - 2026-05-02

### Added
- **Aero-glass + Hexclad-mesh surface treatment** - The launcher chrome now layers a subtle vertical gradient, an interconnected honeycomb mesh texture (Heropatterns tile rendered at brushed-metal-grain scale), an amber corner glow at top-right, and a 1px light-catching top edge with a hairline shadow at the bottom. Theme-aware: cool-dark base + white hex strokes in dark mode; warm-light base + black hex strokes in light mode (opacity perceptually-tuned per mode).
- **Design-token foundation** - Replaces the previous five-variable token system with a real semantic palette (9-step neutral ramp + 6-step accent + state colors, all OKLCH-tuned), spacing scale, radius scale, motion tokens, and type scale. Tailwind v4's `@theme` directive exposes them as utility classes. Legacy `var(--background)` etc. aliases preserved during migration.

### Fixed
- **Result row + Quick Tips clipping** - The empty-query "Recents" header and the multi-line empty-state Quick Tips block were both undercounted in the window-resize math, causing the bottom row / bottom tips to clip at the window edge. Added the recents-header height to the resize calculation and bumped the empty-state height constant to match actual rendered content.

### Changed
- **Form-factor direction committed** - DESIGN.md now commits to the "bar for transient dispatch, workspace window for sustained work" pattern (Raycast/Alfred shape). Phase 2a will ship Scenes editor AND the workspace window together; Phase 2b's MCP chat lands in the workspace from day one. No code change in this release; the workspace window itself lands in the Phase 2a tracking issue.


## [1.6.2] - 2026-05-02

### Changed
- **New Watson mark** - Replaces the bowler-hat illustration with a geometric two-tone "W" whose strokes converge into a downward-arrow vertex at center, doubling as a cursor / launch-point metaphor. The final up-stroke carries the amber-600 brand color so the mark stays unmistakably *Watson* without the costumed-mascot baggage. Updated in both the in-app header and the OS-level icons (Windows taskbar, macOS dock, Linux launcher menus).

### Fixed
- **Stale Quick Tips empty state** - The empty-state panel still taught the bare-letter shortcuts (`n`, `f`, `s`) that were removed in v1.5.1. Now reflects the trailing-space disambiguators (`n `, `f `, `cb `) and backtick for scratchpad — what actually works.
- **WatsonLogo invisible in dark mode** - Hardcoded `fill-gray-700/800` made the logo nearly disappear against the dark `--background`. The new mark uses `currentColor` so it stays legible across themes.
- **OS theme changes propagate without restart** - Watson now subscribes to `prefers-color-scheme` when `theme.mode === 'system'`, so flipping the OS light/dark toggle while Watson is open updates the UI immediately instead of requiring a relaunch.
- **Emoji in panel headers** - Replaced the 📝 (NoteEditor) and 📋 (Scratchpad) emoji with theme-aware SVG icons that match the rest of the chrome.


## [1.6.1] - 2026-05-02

### Fixed
- **Snippet paste reliability** - Replaces the previous PowerShell SendKeys / osascript shell-outs with direct event injection (Win32 `SendInput` on Windows, Quartz `CGEventPost` on macOS). Fixes a Windows-only NumLock-toggle bug where typing a snippet trigger and hitting Enter could close Watson and toggle NumLock instead of pasting (KB179987-style foreground-change race). On macOS, eliminates the second permission prompt for "System Events" Automation — the existing Accessibility grant now covers snippets too.


## [1.6.0] - 2026-05-02

### Added
- **Cross-Platform Switcher Parity** - The "Switch to" feature now works on all three desktop platforms. Search any open window's title or browser tab to focus it directly:
  - **macOS** (#61, #65) - Window enumeration + focus via the Accessibility API (`AXUIElement`); browser tabs via AX tree walk for Safari, Chromium-family (Chrome / Brave / Edge / Vivaldi / Opera) and Arc. Cross-Space activation via `NSRunningApplication.activate`.
  - **Linux X11** (#62) - Window enumeration + focus via EWMH (`_NET_CLIENT_LIST` + `_NET_ACTIVE_WINDOW`) using pure-Rust `x11rb`. Browser tabs (#66) via AT-SPI for Firefox, Chromium-family.
  - **Linux Wayland** - Window switcher on wlroots-based compositors (Sway, Hyprland, river, Wayfire) via `wlr-foreign-toplevel-management-unstable-v1`. GNOME/Mutter and KDE/KWin surface a clear "compositor unsupported" message.
- **macOS Accessibility Onboarding** - First-launch banner detects when the Accessibility permission isn't granted, with one-click "Grant access" (deep-link to System Settings → Privacy & Security → Accessibility) and "Re-check" (re-probes without restarting Watson).

### Changed
- **`focus_window` reliability on Windows** - Direct Win32 FFI replaces the prior PowerShell shell-out so multi-window apps (Brave, VS Code, Slack workspaces) correctly enumerate one row per window instead of one per process. Foreground rights handled via `AttachThreadInput`.

### Technical
- New per-platform deps under `cfg(target_os)` gates: `x11rb`, `zbus` (with `blocking`), `wayland-client`, `wayland-protocols-wlr` on Linux; `core-foundation`, `objc2-app-kit` on macOS; `windows = "0.61"` UIA features on Windows.
- AT-SPI client uses raw zbus proxies (no `atspi` crate) so the dep surface stays small and the search hot path remains synchronous.
- Wayland backend uses per-call connections + 4 roundtrips to drain the protocol bootstrap; toplevel identity is a SipHash of `(app_id, title)` masked to JSON's safe-integer range.


## [1.5.1] - 2026-05-01

### Added
- **Browser Tab Switching** - Browser tabs (Brave, Chrome, Edge, Firefox, Vivaldi, Opera, Arc) now appear individually in search results. Selecting one calls UIA `SelectionItemPattern.Select()` on the underlying TabItem and brings the parent window forward.
- **Multi-Window Switcher** - Each open window of an app surfaces as its own row instead of one-per-process. Switcher uses Win32 `EnumWindows` with a filter pipeline (visible / non-toolwindow / titled / non-cloaked).
- **Empty-State Affordances** - The notes route always surfaces a "Create new note" entry, and the files route always surfaces a "Re-index files now" entry, so users with empty databases have a discoverable next step.

### Fixed
- **Switch-to-Window on Windows** - `focus_window` now uses direct Win32 FFI (`SetForegroundWindow` + `AttachThreadInput`) instead of a PowerShell shell-out. The previous path could not satisfy Windows' foreground-rights model and silently failed.
- **Bare-Letter Shortcuts Eating Searches** - Typing a query starting with `n`, `N`, `f`, or `c` no longer triggers the corresponding internal shortcut. The shortcuts now require a trailing space (`n `, `f `, `cb `) so searches like "Slack" or "node" pass through to results. Bare backtick still opens the scratchpad.


## [1.5.0] - 2026-05-01

## [1.4.0] - 2026-05-01

### Added
- **Gemini Improvements**:
  - **Background File I/O** - Note saving and loading now happen on a background thread for zero UI lag.
  - **Frecency Ranking** - Search results for apps and files are intelligently ranked by both usage frequency and recency.
  - **'Switch to' Windows** - Open windows and browser tabs now appear in search results, allowing instant focus instead of re-launching.
  - **Note Previews** - Inline content snippets in search results give a quick peek into your note contents.
  - **Transactional Integrity** - Guaranteed synchronization between the database and markdown files for notes.
  - **Auto Icon Refresh** - Icons are automatically re-extracted and updated whenever an application is patched by the OS.
- **Snippets** - User-defined text expansion with `;` trigger support and cross-platform paste (WAT-301).
- **Secondary Actions** - Per-result Cmd+K menu for advanced actions like "Reveal in folder" and "Copy path" (WAT-404).
- **Notifications Drawer** - A persistent history of non-fatal events and startup warnings (WAT-406).
- **Window Management** - New system commands for window tiling (`split-left`, `maximize`, `center`, etc.) (WAT-302).
- **Clipboard Pinning** - Persist important clipboard entries across restarts (WAT-303).
- **Clipboard Privacy** - Configurable regex patterns to automatically exclude sensitive data from clipboard history (WAT-303).
- **Confirmation Modals** - Safeguards for destructive actions like deleting notes or clearing history (WAT-405).

### Changed
- **Responsive Layout** - Window width now scales based on monitor resolution; window re-centers on activation (WAT-407).
- **A11y Enhancements** - Comprehensive accessibility audit: improved ARIA roles, combobox semantics, and keyboard navigation (WAT-402).

### Technical
- Migrated to asynchronous note storage using `tokio`.
- Implemented SQLite migration framework v006.
- Added platform shims for window enumeration and focusing.

### Added
- **Notes** - Create, edit, and search markdown notes with `n` prefix (e.g., `n meeting`)
- **Scratchpad** - Quick text capture area accessible via `s` or backtick key
- **File Search** - Search indexed files with `f` prefix (e.g., `f config`)
- **Chained Shortcuts** - Single-key shortcuts when search is empty:
  - `n` - Create new note
  - `N` (Shift+n) - Search notes
  - `f` - Search files
  - `s` or backtick - Open scratchpad
- File search settings panel with configurable indexed paths and exclusion patterns
- Note editor with auto-save, delete confirmation, and keyboard shortcuts (Cmd/Ctrl+S to save)

### Fixed
- Enabled createUpdaterArtifacts in bundle config for signed updates


## [1.2.6] - 2025-12-30

## [1.2.5] - 2025-12-30

### Fixed
- Fixed truncated public key in updater config
- Pinned tauri-action to v0.5.16 to fix latest.json generation bug


## [1.2.4] - 2025-12-30

## [1.2.3] - 2025-12-30

### Fixed
- Auto-updater now generates `latest.json` manifest (added tagName to tauri-action)


## [1.2.2] - 2025-12-30

### Changed
- Updated macOS x86_64 runner from deprecated macos-13 to macos-15-intel

## [1.2.1] - 2025-12-30

### Added
- Tab/Shift+Tab keyboard shortcuts to cycle through search results


## [1.2.0] - 2025-12-30

### Fixed
- Release workflow multiline output handling (EOF delimiter issue)
- Release workflow bash/node script syntax errors

### Security
- Regenerated signing keys after accidental commit
- Added `*.key` patterns to .gitignore

## [1.1.1] - 2024-12-29

### Added
- Auto-update functionality with "Check for Updates" button in settings
- Automatic download and install of updates from GitHub releases

### Fixed
- Window dragging now works on Windows (added missing permissions)
- Windows transparency issues resolved (removed blue border and shadow artifacts)
- Version display now shows actual version from app config instead of hardcoded value

### Changed
- Disabled window transparency for better cross-platform compatibility
- Window now uses solid background color


## [1.0.2] - 2024-12-29

### Fixed
- macOS DMG bundling in GitHub Actions (switched to tauri-action)

### Changed
- Combined version bump and release into single workflow
- Release workflow now triggered manually with version bump selection

## [1.0.1] - 2024-12-29

### Fixed
- GitHub Actions CI workflow (corrected rust-toolchain action name)
- Windows icon now proper ICO format with multiple sizes (16-256px)
- Added icon.png and icon.ico to Tauri bundle configuration

## [1.0.0] - 2024-12-29

### Added
- App launcher with fuzzy search
- Web search with customizable keywords (Google, DuckDuckGo, GitHub, YouTube, etc.)
- Clipboard history with `cb` or `clip` command
- System commands with `>` prefix (sleep, restart, lock, etc.)
- Custom web searches with instance support (e.g., Jira, Confluence)
- Theme support (light, dark, system)
- Global hotkey activation (Alt+Space)
- Dynamic window resizing
- Settings panel with quick configuration
- Watson bowler hat icon

### Technical
- Built with Tauri 2.x, React 18, TypeScript, Tailwind CSS v4
- SQLite database for persistent storage
- Fuzzy matching with skim algorithm
- Cross-platform support (Linux, macOS, Windows)
