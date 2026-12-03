# Watson

A keyboard launcher for Windows and macOS. Press Alt+Space (Option+Space
on a Mac), type a few letters, press Enter.

- Apps, files and folders by name
- Open windows and browser tabs
- Web searches by keyword, such as `g flutter`
- Clipboard history, snippets and notes
- Arithmetic and unit conversion as you type
- Scenes that open the apps, folders and pages for a piece of work
- Script commands: a keyword that runs a script of yours and lists
  what it prints

## Install

Download from the [newest release](https://github.com/William-Long-II/watson/releases/latest):

- **Windows:** run `Watson-<version>-setup.exe`. It installs for you
  alone and asks for no administrator.
- **macOS:** unzip `Watson-<version>-macos.zip` and move the app into
  Applications. It is not yet signed by Apple, so the first time,
  right-click it and choose Open.

After that Watson offers newer versions itself, under Settings → About
and as "Update Watson" in the bar.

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
