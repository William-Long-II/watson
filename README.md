# Watson

A keyboard launcher for Windows, macOS and Linux. Press Alt+Space
(Option+Space on a Mac), type a few letters, press Enter.

- Apps, files and folders by name
- Open windows and browser tabs
- Browser bookmarks, and history with `h` and a space
- Web searches by keyword, such as `g flutter`, and quicklinks: a
  keyword that opens a page of yours, such as `mail`
- Clipboard history, snippets and notes
- Snippets that expand as you type them, on Windows for now: turn on
  "Expand snippets as you type them" under Snippets in Settings, and
  `;` and a snippet's keyword, such as `;sig`, typed in any app is
  replaced by the snippet. The prefix can be changed there. It works
  only in boxes that tell Windows they are text boxes and not
  password boxes: password boxes and other secure fields are left
  alone, and so is anything Windows can't say for sure, such as a
  page still opening, or a search box that moves a highlight through
  its suggestions as you type. A text box that a page makes a
  password box while you type in it is noticed within a key or two,
  so those first letters reach Watson's memory, though nothing is
  expanded there. Snippets that ask for something with
  `{input:Name}` are left alone too, as are keys sent by other
  programs. A line break in a snippet is typed as Enter, so in a chat
  app where Enter sends, a two-line snippet sends its first line by
  itself. Watson keeps only the last few characters typed, enough
  to match the longest keyword, in memory, and forgets them when you
  click, press an arrow key or a shortcut, or move to another field;
  nothing typed is written anywhere. The switch is set on each
  computer and does not sync
- Arithmetic and unit conversion as you type
- Emoji and symbols: `:` and a name (`:smile`, `:thumbs up`,
  `:euro`) lists emoji and symbols, the one named first; `:heart:`,
  with the closing colon chat apps use, is `:heart`. A word typed
  without `:`, such as `arrow`, `euro` or `clock`, lists symbols too,
  but always under everything else and the web search, so Enter does
  what it did before. With the web search turned off, such a word
  that finds only symbols starts with none chosen: press Down to pick
  one. Enter pastes the one chosen into
  the app you were in. Names are in English; skin tones and the
  newest emoji are not listed yet
- Scenes that open the apps, folders and pages for a piece of work,
  and put each window where it goes: end a line with `@ left`,
  `@ right`, `@ full` or `@ centre`, and `screen 2` to choose a screen
  (`Visual Studio Code @ left screen 2`); a screen that is not there
  means the main one. A page that opens as a tab in a browser already
  open takes the browser's next new window, so put a browser line
  with a place before the pages. Once a scene has run, Ctrl+K on it
  offers Close, which closes the windows that run opened, as their
  close buttons would, so unsaved work still asks first; what was open
  before is left alone, as is a browser window with more than one tab,
  and any window of Arc, Zen, LibreWolf, Waterfox, Floorp or your
  default browser if Watson does not read its tabs. Another browser
  whose tabs Watson does not read still has its windows closed
- Scenes that start by themselves: give a scene a time and the days
  it starts on, or a screen that starts it when connected (a monitor
  at your desk, say), and turn on "Let scenes start by themselves on this
  computer" under Scenes in Settings, on each computer you want it on.
  A notification says when one starts; click it to see the scene in
  the bar. Asleep, locked or with Watson closed at the time, the scene
  starts when you are back if that is within 30 minutes, and is
  otherwise missed, as Settings then says. A scene started in the
  last 15 minutes, by hand or by itself, is not started again. The
  times and screens sync with the scenes; the switch does not. A
  screen counts once connected for 5 seconds, so a dock that flickers
  or a screen that blinks as the computer sleeps does not start
  anything; one connected while the screen is locked starts its scene
  on unlocking, within 30 minutes. On Linux, screens are read from the
  kernel (/sys/class/drm), so a driver that does not list them there
  gives none to choose. A Mac asks once whether Watson may show
  notifications
- Script commands: a keyword that runs a script of yours and lists
  what it prints
- The same settings on each computer: pick a folder that OneDrive,
  iCloud Drive or Dropbox keeps in step, under About in Settings.
  Scripts, the folders files and notes are found in, the clipboard
  history, notes and browser history stay on each computer
- Ask an AI, off until you turn it on in Settings and add your own
  key for Claude (Anthropic), ChatGPT (OpenAI) or Gemini (Google):
  `ai` and a question, then Enter. Only the question is sent, with a
  short instruction to answer briefly, and only when you press Enter;
  the service bills your account and its own rules on data apply. The
  key is kept in Credential Manager, the Keychain or your keyring
  (GNOME Keyring or KWallet), on that computer alone: never in
  Watson's files, an export or the sync folder. A Linux with no
  keyring cannot keep one

## Keys

| | Windows and Linux | macOS |
| --- | --- | --- |
| Open or close the bar | Alt+Space | Option+Space |
| Open what is chosen | Enter | Enter |
| What else a result can do | Ctrl+K, or → at the end of what is typed | Cmd+K, or → |
| The first of those (a file: show it in its folder) | Ctrl+Enter | Cmd+Enter |
| Show the chosen file, clipboard entry, note or script row's preview at the right | Ctrl+P | Cmd+P |
| Settings | Ctrl+, | Cmd+, |
| Close the bar | Esc | Esc |

The key that opens the bar can be changed in Settings.

## Install

Download from the [newest release](https://github.com/William-Long-II/watson/releases/latest):

- **Windows:** run `Watson-<version>-setup.exe`. It installs for you
  alone and asks for no administrator.
- **macOS:** unzip `Watson-<version>-macos.zip` and move the app into
  Applications. It is signed and notarised, so it opens as any
  downloaded app does.
- **Linux (a preview, run so far only by automated tests):** on Ubuntu
  24.04, Debian 13 or newer, install `Watson-<version>-linux-amd64.deb`
  (`sudo apt install ./Watson-<version>-linux-amd64.deb`); Watson is
  then in the desktop's menu and runs as `watson-launcher`. Anywhere
  else, unpack `Watson-<version>-linux-x64.tar.gz` somewhere in your
  home folder and run `watson/watson`; `watson/add-to-menu.sh` puts it
  in the desktop's menu. It needs GTK 3 and an X11 session. Under
  Wayland the hotkey cannot be claimed: give your desktop a keyboard
  shortcut that runs `watson-launcher` (or `watson/watson`), which
  shows the bar of the copy already running. Scenes place only the
  windows of apps running through XWayland; those running natively on
  Wayland open where the desktop puts them.

After that Watson offers newer versions itself, under Settings → About
and as "Update Watson" in the bar. A copy installed from the `.deb`
says when there is a newer one and opens its page; the new `.deb` is
installed over the old in the same way.

## Coming from Watson 1

Watson 2 is a new app, not an update to Watson 1. Watson 1 will not
find it by looking for updates, and installing 2 does not remove 1 or
bring its settings and history across. Install Watson 2, then remove
Watson 1 from Windows' installed apps.

Watson 1 is no longer developed. Its code is in this repository's
history, last at the tag `v1.8.0`.

## Building it

The app is under [`app/`](app/README.md); that page says how to build,
test and release it, and how it is laid out.

## License

MIT; see [LICENSE](LICENSE).

The emoji and symbol names and keywords come from Unicode's emoji data
and CLDR, under the Unicode License v3; see
[app/assets/emoji/LICENSE-Unicode.txt](app/assets/emoji/LICENSE-Unicode.txt).
