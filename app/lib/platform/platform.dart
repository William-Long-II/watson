/// What the app needs from the operating system. Each OS implements
/// these in its own folder; tests use fakes.
library;

import '../scenes/scene.dart';
import '../update/release.dart';

import 'dart:io';
import 'dart:typed_data';

/// A global key combination: some of Ctrl, Alt, Shift and, on a Mac,
/// Command with one key.
class Hotkey {
  const Hotkey({
    this.ctrl = false,
    this.alt = false,
    this.shift = false,
    this.cmd = false,
    required this.key,
  });

  static const altSpace = Hotkey(alt: true, key: 'Space');

  final bool ctrl;
  final bool alt;
  final bool shift;
  final bool cmd;

  /// `Space`, a capital letter, a digit, or `F1` to `F12`.
  final String key;

  static final _keys = RegExp(r'^(Space|[A-Z]|[0-9]|F[1-9]|F1[0-2])$');

  /// Whether [key] is one a hotkey can end in.
  static bool isKey(String key) => _keys.hasMatch(key);

  /// Without a modifier the key could no longer be typed anywhere.
  bool get isUsable => (ctrl || alt || shift || cmd) && isKey(key);

  /// How the combination is written for the user, with the names
  /// their keyboard has for the keys.
  String get label => labelOn(mac: Platform.isMacOS);

  /// [label] as a Mac writes it, or as Windows and Linux do.
  String labelOn({required bool mac}) => [
    if (ctrl) 'Ctrl',
    if (alt) mac ? 'Option' : 'Alt',
    if (shift) 'Shift',
    if (cmd) 'Cmd',
    key,
  ].join('+');

  Map<String, Object> toJson() => {
    'ctrl': ctrl,
    'alt': alt,
    'shift': shift,
    'cmd': cmd,
    'key': key,
  };

  /// Null when [json] is not a hotkey this version can register.
  static Hotkey? fromJson(Object? json) {
    if (json is! Map) return null;
    final key = json['key'];
    if (key is! String) return null;
    final hotkey = Hotkey(
      ctrl: json['ctrl'] == true,
      alt: json['alt'] == true,
      shift: json['shift'] == true,
      cmd: json['cmd'] == true,
      key: key,
    );
    return hotkey.isUsable ? hotkey : null;
  }

  @override
  bool operator ==(Object other) =>
      other is Hotkey &&
      other.ctrl == ctrl &&
      other.alt == alt &&
      other.shift == shift &&
      other.cmd == cmd &&
      other.key == key;

  @override
  int get hashCode => Object.hash(ctrl, alt, shift, cmd, key);
}

sealed class BarWindowEvent {
  const BarWindowEvent();
}

/// The hotkey was pressed and the bar is now on screen.
final class BarShown extends BarWindowEvent {
  const BarShown({required this.nativeMs, required this.tookFocus});

  /// Milliseconds from the key press to the window being shown.
  final double nativeMs;
  final bool tookFocus;
}

/// The user clicked or switched to another window.
final class BarBlurred extends BarWindowEvent {
  const BarBlurred();
}

/// The hotkey was pressed while the bar was already on screen.
final class BarHotkeyWhileOpen extends BarWindowEvent {
  const BarHotkeyWhileOpen();
}

/// "Settings" was chosen from the notification-area menu.
final class SettingsRequested extends BarWindowEvent {
  const SettingsRequested();
}

/// The user copied [text] somewhere. Not sent for copies an app marked
/// as private, as password managers do.
final class ClipboardCopied extends BarWindowEvent {
  const ClipboardCopied(this.text, {this.app = '', this.appId = ''});
  final String text;

  /// The program it was copied in, as the OS names it; empty when that
  /// could not be told.
  final String app;

  /// The program's identifier, which unlike [app] is not translated:
  /// its bundle identifier on a Mac, such as `com.apple.Passwords`.
  /// Empty on Windows and Linux, and when it could not be told.
  final String appId;
}

/// The user copied a picture somewhere; [png] is the whole of it.
final class ClipboardImageCopied extends BarWindowEvent {
  const ClipboardImageCopied(
    this.png,
    this.width,
    this.height, {
    this.app = '',
    this.appId = '',
  });
  final Uint8List png;
  final int width;
  final int height;

  /// See [ClipboardCopied.app].
  final String app;

  /// See [ClipboardCopied.appId].
  final String appId;
}

/// The user copied files or folders in the file manager.
final class ClipboardFilesCopied extends BarWindowEvent {
  const ClipboardFilesCopied(this.paths, {this.app = '', this.appId = ''});
  final List<String> paths;

  /// See [ClipboardCopied.app].
  final String app;

  /// See [ClipboardCopied.appId].
  final String appId;
}

/// The computer is going to sleep.
final class ComputerSleeping extends BarWindowEvent {
  const ComputerSleeping();
}

/// The computer has woken from sleep.
final class ComputerWoke extends BarWindowEvent {
  const ComputerWoke();
}

/// The screen was locked, or the user switched away from their session.
final class ScreenLocked extends BarWindowEvent {
  const ScreenLocked();
}

/// The screen was unlocked.
final class ScreenUnlocked extends BarWindowEvent {
  const ScreenUnlocked();
}

/// The clock or the time zone was changed. Not told on Linux.
final class ClockChanged extends BarWindowEvent {
  const ClockChanged();
}

/// A screen was connected or disconnected, or the screens changed in
/// some other way, as in their size: [Desktop.screens] says which are
/// there now.
final class ScreensChanged extends BarWindowEvent {
  const ScreensChanged();
}

/// The displays turned off to save power, the computer still awake.
/// Not told on Linux.
final class ScreensAsleep extends BarWindowEvent {
  const ScreensAsleep();
}

/// The displays turned back on.
final class ScreensAwake extends BarWindowEvent {
  const ScreensAwake();
}

/// The user clicked a notification Watson showed with [tag].
final class NotificationClicked extends BarWindowEvent {
  const NotificationClicked(this.tag);
  final String tag;
}

/// The user's session: whether its screen is locked, and the OS's
/// notifications.
abstract interface class Desktop {
  /// False when it cannot be told.
  Future<bool> isLocked();

  /// Shows a notification; clicking it sends [NotificationClicked] with
  /// [tag].
  Future<void> notify(String title, String body, {required String tag});

  /// Whether the OS lets Watson show notifications. Only a Mac asks the
  /// user; elsewhere this is true.
  Future<bool> notificationsAllowed();

  /// Asks the user, on a Mac, to let Watson show notifications; the
  /// OS asks only once. Whether they are allowed.
  Future<bool> allowNotifications();

  /// The screens connected now, built-in ones too.
  Future<List<Screen>> screens();
}

/// A screen connected to the computer.
class Screen {
  const Screen({required this.id, required this.name, this.builtIn = false});

  /// The same for the same monitor on every computer and system: its
  /// maker's three letters, product code and serial number, as the
  /// monitor itself tells them (its EDID); or, where the system does
  /// not pass those on, its maker and model. The serial written out in
  /// words comes first, as two monitors of a kind may share the number.
  final String id;

  /// What the user calls it, such as "DELL U2723QE".
  final String name;

  /// Whether it is the laptop's own screen.
  final bool builtIn;

  /// The screen a runner describes in [json]: the monitor's `edid`
  /// bytes; or its `vendor`, `product` and `serial` numbers, with the
  /// serial in words as `serialText` when known; or only its `make` and
  /// `name`. Null when none of these is there.
  static Screen? fromNative(Object? json) {
    if (json is! Map) return null;
    final builtIn = json['builtIn'] == true;
    var name = json['name'] is String ? (json['name'] as String).trim() : '';
    final make = json['make'] is String ? (json['make'] as String).trim() : '';
    final edid = json['edid'];
    int? vendor = json['vendor'] is int ? json['vendor'] as int : null;
    int? product = json['product'] is int ? json['product'] as int : null;
    int? serial = json['serial'] is int ? json['serial'] as int : null;
    var serialText = json['serialText'] is String
        ? (json['serialText'] as String).trim()
        : '';
    if (edid is List<int> && edid.length >= 128 && _isEdid(edid)) {
      vendor = edid[8] << 8 | edid[9];
      product = edid[10] | edid[11] << 8;
      serial = edid[12] | edid[13] << 8 | edid[14] << 16 | edid[15] << 24;
      serialText = _edidText(edid, 0xFF) ?? '';
      if (name.isEmpty) name = edidName(edid) ?? '';
    }
    final letters = vendor == null ? null : makerLetters(vendor);
    final String id;
    if (letters != null && product != null) {
      final code = product.toRadixString(16).toUpperCase().padLeft(4, '0');
      id = serialText.isNotEmpty
          ? '$letters:$code:$serialText'
          : serial == null || serial == 0
          ? '$letters:$code'
          : '$letters:$code:$serial';
    } else {
      final words = [make, name].where((w) => w.isNotEmpty).join(' ');
      if (words.isEmpty) return null;
      id = 'model:$words';
    }
    if (name.isEmpty) name = [?letters, if (make.isNotEmpty) make].join(' ');
    if (name.isEmpty) name = 'A screen';
    return Screen(id: id, name: name, builtIn: builtIn);
  }

  /// What to call each of [screens], by id: its name, with the end of
  /// its serial when another has the same name, as two monitors of one
  /// model do.
  static Map<String, String> namesOf(List<Screen> screens) {
    final counts = <String, int>{};
    for (final screen in screens) {
      counts[screen.name] = (counts[screen.name] ?? 0) + 1;
    }
    return {
      for (final screen in screens)
        screen.id: (counts[screen.name] ?? 0) > 1
            ? '${screen.name} …${_serialEnd(screen.id)}'
            : screen.name,
    };
  }

  /// The last four characters of the serial in [id], or of the id when
  /// it has no serial.
  static String _serialEnd(String id) {
    final parts = id.split(':');
    final serial = parts.length == 3 ? parts.last : id;
    return serial.length <= 4 ? serial : serial.substring(serial.length - 4);
  }

  static bool _isEdid(List<int> edid) =>
      edid[0] == 0 &&
      edid[7] == 0 &&
      Iterable<int>.generate(6, (i) => i + 1).every((i) => edid[i] == 0xFF);

  /// The maker's three capital letters, packed five bits each into the
  /// 16-bit number [vendor] as EDID has them (`DEL` is 0x10AC); null
  /// when they are not letters.
  static String? makerLetters(int vendor) {
    final codes = [vendor >> 10 & 0x1F, vendor >> 5 & 0x1F, vendor & 0x1F];
    if (codes.any((c) => c < 1 || c > 26)) return null;
    return String.fromCharCodes([for (final c in codes) 0x40 + c]);
  }

  /// The monitor's name, from the EDID's name descriptor; null when it
  /// has none.
  static String? edidName(List<int> edid) => _edidText(edid, 0xFC);

  /// The text of the EDID's descriptor of [kind]: 0xFC for the name,
  /// 0xFF for the serial.
  static String? _edidText(List<int> edid, int kind) {
    for (var at = 54; at + 18 <= 126; at += 18) {
      if (edid[at] == 0 && edid[at + 1] == 0 && edid[at + 3] == kind) {
        final text = String.fromCharCodes(
          edid.sublist(at + 5, at + 18).takeWhile((c) => c != 0x0A),
        ).trim();
        if (text.isNotEmpty) return text;
      }
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is Screen && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);

  @override
  String toString() => 'Screen($id, $name${builtIn ? ', built in' : ''})';
}

/// The bar's native window.
abstract interface class BarWindow {
  Stream<BarWindowEvent> get events;

  /// Makes [hotkey] show the bar, in place of any earlier one. False
  /// when another app already holds that combination. With null, no
  /// hotkey is held, which is how a new one can be typed.
  Future<bool> setHotkey(Hotkey? hotkey);

  /// Shows the bar without the hotkey being pressed.
  Future<void> show();

  /// Hides the bar once the current frame is drawn, and gives focus
  /// back to the window the user came from.
  Future<void> hide();

  /// Colours the window's one-pixel outline; [rgb] is 0xRRGGBB.
  Future<void> setBorderColor(int rgb);

  /// Lets the user drag the window, starting from the mouse press now
  /// in progress. The next show puts it back in the middle.
  Future<void> startDrag();

  /// Chooses which kinds of copy are reported as events. None are
  /// until this is called.
  Future<void> setClipboardKinds({
    required bool text,
    required bool images,
    required bool files,
  });

  /// Presses the paste shortcut in whichever window has the keyboard.
  /// Call after [hide], which hands the keyboard back.
  Future<void> paste();

  Future<void> quit();

  /// Starts Watson afresh in place of this copy, without waiting for
  /// its window to close. With [show] the new copy shows its bar. Does
  /// nothing where that cannot be done.
  Future<void> restart({required bool show});
}

/// Whether the OS starts the app when the user signs in.
abstract interface class SignInLaunch {
  Future<bool> isEnabled();
  Future<void> setEnabled(bool enabled);
}

/// The system clipboard.
abstract interface class TextClipboard {
  /// Copies [text]. A [concealed] copy is marked, where the OS has a
  /// way, so that Watson's own clipboard history and other clipboard
  /// tools (Win+V, history apps) leave it out: it may hold what was
  /// typed for a snippet field, a password say.
  Future<void> copy(String text, {bool concealed = false});

  /// The text on the clipboard now, if it holds any.
  Future<String?> read();

  /// Copies the picture in the PNG file at [pngPath].
  Future<void> copyImage(String pngPath);

  /// Copies files and folders, as the file manager would.
  Future<void> copyFiles(List<String> paths);
}

/// Opens things with the app the OS associates with them.
abstract interface class Opener {
  /// False when the OS refused, for example because the file is gone.
  bool open(String path);

  /// Shows [path] selected in its folder, in the file manager.
  void reveal(String path);

  /// Starts the app at [path] as administrator, which Windows asks
  /// the user about first. Windows alone offers it.
  void openAsAdmin(String path);

  /// Shows, selected, the program the app shortcut at [path] starts,
  /// or the shortcut itself when it names none. Windows alone offers it.
  void showInstallFolder(String path);

  /// Asks the user which app to open [path] with.
  void openWith(String path);

  /// Shows the file manager's Properties, or Get Info, for [path].
  void showProperties(String path);

  /// Moves [path] to the Recycle Bin, or the Trash. The bar has gone
  /// by then: Windows says itself when it cannot; elsewhere a failure
  /// goes unsaid.
  Future<void> trash(String path);
}

/// Runs a program of the user's and gives back what it printed.
abstract interface class ScriptRunner {
  /// Starts [program] with [arguments] and then [query], which is
  /// also in the environment as `WATSON_QUERY`. Ends it when it
  /// takes longer than [timeout], or when [stop] completes. While it
  /// runs, [onLines] is given every whole line printed so far each time
  /// more of them arrive, until it answers false: nothing more printed
  /// is wanted before the end.
  ///
  /// Throws a `ScriptFailure` when it cannot be started, is ended,
  /// or ends with anything but success.
  Future<String> run(
    String program,
    List<String> arguments, {
    required String query,
    required Duration timeout,
    Future<void>? stop,
    bool Function(String printed)? onLines,
  });
}

/// Why looking for an update, or fetching one, did not work, in words
/// for the user.
class UpdateFailure implements Exception {
  const UpdateFailure(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Where releases are published.
abstract interface class UpdateFeed {
  /// The text that describes the newest release.
  Future<String> manifest();

  /// Fetches the installer of [release] and gives back where it was
  /// put, having checked it is the file that was published.
  Future<String> download(
    Release release, {
    void Function(double done)? onProgress,
  });
}

/// Runs an installer that replaces this copy of Watson.
abstract interface class UpdateInstaller {
  /// Starts the installer at [path] and leaves it running. Watson
  /// should close straight after.
  Future<void> install(String path);
}

/// The folders the OS gives each user.
class UserFolders {
  const UserFolders({required this.home, required this.usual});

  /// The user's own folder, which the others are usually inside.
  final String home;

  /// Where people keep files: the desktop, documents and downloads.
  final List<String> usual;
}

/// A window of another app.
class OpenWindow {
  const OpenWindow({
    required this.id,
    required this.title,
    required this.program,
    required this.path,
    this.isApp = false,
  });

  /// What the OS knows the window by, for as long as it is open.
  final int id;
  final String title;

  /// What the app calls itself, such as "Google Chrome".
  final String program;

  /// The app's program file, whose icon is the window's. Empty when the
  /// OS will not say.
  final String path;

  /// Whether this is an app itself rather than one of its windows, as
  /// macOS lists an app that has no window with a name, or that did not
  /// say what its windows are. It can be brought forward, not moved.
  final bool isApp;
}

/// A tab in a browser window.
class BrowserTab {
  const BrowserTab({
    required this.window,
    required this.index,
    required this.title,
  });

  final OpenWindow window;

  /// Its place among the window's tabs when they were read.
  final int index;
  final String title;
}

/// What can be done to another app's window besides bringing it forward.
enum WindowChange {
  minimise,
  nextScreen,
  close,
  leftHalf,
  rightHalf,
  maximise,
  centre,
}

/// What can be done to the computer itself, found by name in the bar.
enum SystemCommand {
  lock,
  sleep,
  restart,
  shutDown,
  signOut,
  emptyTrash,
  mute,
  unmute,
  darkMode,
  lightMode;

  String get title => switch (this) {
    lock => 'Lock Screen',
    sleep => 'Sleep',
    restart => 'Restart',
    shutDown => 'Shut Down',
    signOut => Platform.isMacOS ? 'Log Out' : 'Sign Out',
    emptyTrash => Platform.isWindows ? 'Empty Recycle Bin' : 'Empty Trash',
    mute => 'Mute Sound',
    unmute => 'Unmute Sound',
    darkMode => 'Dark Mode',
    lightMode => 'Light Mode',
  };

  /// What Enter does, as said beside the row.
  String get verb => switch (this) {
    lock => 'Lock',
    shutDown => 'Shut down',
    signOut => Platform.isMacOS ? 'Log out' : 'Sign out',
    emptyTrash => 'Empty',
    mute => 'Mute',
    unmute => 'Unmute',
    darkMode || lightMode => 'Switch',
    sleep || restart => title,
  };

  /// Whether it cannot be taken back, and so is asked about first.
  bool get asksFirst => switch (this) {
    restart || shutDown || signOut || emptyTrash => true,
    _ => false,
  };
}

/// A setting of the computer's that goes from 0 to 100.
enum Level {
  volume('Volume'),
  brightness('Brightness');

  const Level(this.title);

  final String title;
}

/// Somewhere sound can be played: speakers, headphones, a screen.
class SoundOutput {
  const SoundOutput({required this.id, required this.name, this.inUse = false});

  /// What the OS knows it by, to be handed back to choose it.
  final String id;

  /// As the OS's own sound settings show it.
  final String name;

  /// Whether sound plays there now.
  final bool inUse;
}

/// Does what a [SystemCommand] names, and changes the computer's own
/// settings, by the OS's own means. The bar has gone by then, so a
/// failure goes unsaid.
abstract interface class SystemControl {
  Future<void> run(SystemCommand command);

  /// Where [level] stands now, from 0 to 100; null where it is not
  /// known, as for the brightness of a screen that does not say.
  Future<int?> level(Level level);

  /// Sets [level] to [percent], from 0 to 100. Setting the volume
  /// unmutes the sound, so that it is heard.
  Future<void> setLevel(Level level, int percent);

  /// Where sound can be played now; empty where that is not known.
  Future<List<SoundOutput>> outputs();

  /// Plays sound through the output [id] names from now on.
  Future<void> useOutput(String id);
}

/// What is open on the desktop, and bringing it to the front.
abstract interface class WindowSwitcher {
  /// Other apps' windows, the most recently used first.
  Future<List<OpenWindow>> windows();

  /// The tabs of each of [browsers], which are browser windows.
  Future<List<BrowserTab>> tabs(List<OpenWindow> browsers);

  /// Call while the bar is still up: the OS lets the app with the
  /// keyboard hand it on, and no other.
  Future<void> focus(int windowId);

  Future<void> focusTab(BrowserTab tab);

  /// Closes the window as its own close button would, so an app with
  /// unsaved work still asks; minimises it; moves it to the same place
  /// on the next screen; or fills its screen, or half of it, or puts it
  /// in the middle. With no [windowId], the window with the keyboard.
  Future<void> change(int? windowId, WindowChange change);

  /// Puts the window in [part] of a screen: the OS's main screen for 0,
  /// otherwise the screen of that number, counted from 1 left to right
  /// as the screens are arranged; the main one when there is no such
  /// screen. `full` fills that screen as maximising would.
  Future<void> place(int windowId, ScenePart part, int screen);

  /// What the window of the program [target] opens in may go by: the
  /// program file, as [OpenWindow.path] names programs (for an app its
  /// own; for a file, folder or link the one the OS opens it with), and
  /// on Linux also the window class its desktop file gives, as
  /// [OpenWindow.program] names programs there. Empty when the OS will
  /// not say.
  Future<List<String>> whatOpens(String target);

  /// Whether the OS lets Watson move other apps' windows: on macOS only
  /// once it is allowed under Accessibility.
  Future<bool> mayPlace();
}

/// The OS's own window for choosing a folder, or a file.
abstract interface class FolderPicker {
  /// Null when the user closed it without choosing.
  Future<String?> pick();

  /// The same, for one file.
  Future<String?> pickFile();
}

/// An icon as premultiplied BGRA pixels.
class IconPixels {
  const IconPixels(this.bytes, this.width, this.height);
  final Uint8List bytes;
  final int width;
  final int height;
}

/// Reads the icons the OS shows for files.
abstract interface class IconSource {
  /// The icon of each path, in order; null where the OS has none.
  Future<List<IconPixels?>> load(List<String> paths);
}

/// The OS's own safe place for secrets, such as a key for a service:
/// Credential Manager on Windows, the Keychain on a Mac and the Secret
/// Service (GNOME Keyring or KWallet) on Linux. What is kept there stays
/// on this computer and is never in Watson's own files.
abstract interface class KeyStore {
  /// The secret kept under [name], or null when there is none, or none
  /// can be read.
  Future<String?> read(String name);

  /// Keeps [secret] under [name], in place of any kept there before.
  /// Throws [KeyStoreFailure] when it could not be kept.
  Future<void> write(String name, String secret);

  /// Forgets what is kept under [name]; nothing when there is none.
  /// Throws [KeyStoreFailure] when it could not be forgotten.
  Future<void> delete(String name);
}

/// Why a secret could not be kept or forgotten, in words for the user.
class KeyStoreFailure implements Exception {
  const KeyStoreFailure(this.message);
  final String message;

  @override
  String toString() => message;
}

/// A key the user pressed in another app, as the runner passes it on
/// to be matched against snippets' keywords. Keys in secure fields and
/// password boxes, and in Watson's own windows, are never passed on.
sealed class TypedKey {
  const TypedKey();
}

/// A key that typed [text], usually one character. [number] counts the
/// keys passed on, so a replacement can be refused when more came
/// after the one it answers.
final class KeyTyped extends TypedKey {
  const KeyTyped(this.text, this.number);
  final String text;
  final int number;
}

/// Backspace.
final class KeyBack extends TypedKey {
  const KeyBack();
}

/// Anything after which what was typed lately no longer sits before
/// the caret: a click, an arrow key, a shortcut, another field or app.
final class KeysReset extends TypedKey {
  const KeysReset();
}

/// The keyboard watch that lets snippets expand as they are typed in
/// any app.
abstract interface class KeyWatch {
  /// The keys pressed while [watch] is on.
  Stream<TypedKey> get keys;

  /// Starts or stops watching the keyboard. False when it could not be
  /// started; nothing is watched then.
  Future<bool> watch(bool on);

  /// Takes back [erase] characters before the caret and types [text] in
  /// their place, in whichever app has the keyboard. Does nothing, and
  /// gives false, when a key came after the one numbered [after], when
  /// a secure field now has the keyboard, or when the OS refused.
  Future<bool> replace({
    required int after,
    required int erase,
    required String text,
  });
}
