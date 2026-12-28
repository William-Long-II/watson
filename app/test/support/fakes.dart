import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:watson/browsers/browser_pages.dart';
import 'package:watson/browsers/browser_profiles.dart';
import 'package:watson/browsers/browsers_source.dart';
import 'package:watson/calc/currency_rates.dart';
import 'package:watson/calc/dates.dart';
import 'package:watson/calc/zones.dart';
import 'package:watson/apps/apps_source.dart';
import 'package:watson/ask/asker.dart';
import 'package:watson/clipboard/clipboard_history.dart';
import 'package:watson/emoji/emoji_table.dart';
import 'package:watson/files/files_source.dart';
import 'package:watson/files/folder_watch.dart';
import 'package:watson/notes/note_store.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/scenes/scene.dart';
import 'package:watson/scenes/scene_placer.dart';
import 'package:watson/scripts/script_command.dart';
import 'package:watson/search/usage.dart';
import 'package:watson/state/icon_store.dart';
import 'package:watson/state/icons.dart';
import 'package:watson/state/providers.dart';
import 'package:watson/state/settings.dart';
import 'package:watson/update/release.dart';

class FakeBarWindow implements BarWindow {
  final _events = StreamController<BarWindowEvent>.broadcast(sync: true);

  /// What [setHotkey] answers.
  bool hotkeyFree = true;

  /// Hotkeys that another app holds, whatever [hotkeyFree] says.
  final taken = <Hotkey>{};

  /// Every call to [setHotkey], in order.
  final hotkeys = <Hotkey?>[];
  int shows = 0;
  int hides = 0;
  int quits = 0;
  int drags = 0;
  int pastes = 0;

  /// The last kinds asked for, as `(text, images, files)`.
  (bool, bool, bool)? clipboardKinds;

  void emit(BarWindowEvent event) => _events.add(event);

  @override
  Stream<BarWindowEvent> get events => _events.stream;

  @override
  Future<bool> setHotkey(Hotkey? hotkey) async {
    hotkeys.add(hotkey);
    return hotkey == null || (hotkeyFree && !taken.contains(hotkey));
  }

  @override
  Future<void> show() async => shows++;

  @override
  Future<void> hide() {
    hides++;
    // As when the frame it waits for is never drawn.
    return hideHangs ? Completer<void>().future : Future.value();
  }

  bool hideHangs = false;

  @override
  Future<void> setBorderColor(int rgb) async {}

  @override
  Future<void> startDrag() async => drags++;

  @override
  Future<void> setClipboardKinds({
    required bool text,
    required bool images,
    required bool files,
  }) async => clipboardKinds = (text, images, files);

  @override
  Future<void> paste() async => pastes++;

  @override
  Future<void> quit() async => quits++;

  /// Whether each restart was to show the bar.
  final restarts = <bool>[];

  @override
  Future<void> restart({required bool show}) async => restarts.add(show);
}

/// A session whose screen is locked while [locked], and which keeps
/// the notifications shown.
class FakeDesktop implements Desktop {
  bool locked = false;

  /// Whether a Mac would show notifications, and whether the user lets
  /// it when asked.
  bool allowed = true;
  bool allowsWhenAsked = true;
  int asks = 0;
  final shown = <({String title, String body, String tag})>[];

  /// The screens connected now; [screens] fails while [screensFail].
  var connected = <Screen>[];
  var screensFail = false;
  int screenLooks = 0;

  @override
  Future<List<Screen>> screens() async {
    screenLooks++;
    if (screensFail) throw Exception('no screens');
    return [...connected];
  }

  @override
  Future<bool> isLocked() async => locked;

  @override
  Future<void> notify(String title, String body, {required String tag}) async =>
      shown.add((title: title, body: body, tag: tag));

  @override
  Future<bool> notificationsAllowed() async => allowed;

  @override
  Future<bool> allowNotifications() async {
    asks++;
    return allowed = allowed || allowsWhenAsked;
  }
}

class FakeSignInLaunch implements SignInLaunch {
  bool enabled = false;

  @override
  Future<bool> isEnabled() async => enabled;

  @override
  Future<void> setEnabled(bool value) async => enabled = value;
}

class FakeClipboard implements TextClipboard {
  final copied = <String>[];

  /// Whether another app holds the clipboard, so that no copy is made.
  bool busy = false;

  void _open() {
    if (busy) throw Exception('clipboard-busy');
  }

  /// Which of [copied] were concealed, by position.
  final concealed = <bool>[];

  @override
  Future<void> copy(String text, {bool concealed = false}) async {
    _open();
    copied.add(text);
    this.concealed.add(concealed);
  }

  /// What [read] finds.
  String? text;

  /// When set, each read fails.
  bool readFails = false;

  /// When set, each read waits until it completes.
  Completer<void>? readHold;

  @override
  Future<String?> read() async {
    await readHold?.future;
    if (readFails) throw Exception('clipboard-unreadable');
    return text;
  }

  final copiedImages = <String>[];
  final copiedFiles = <List<String>>[];

  @override
  Future<void> copyImage(String pngPath) async {
    _open();
    copiedImages.add(pngPath);
  }

  @override
  Future<void> copyFiles(List<String> paths) async {
    _open();
    copiedFiles.add(paths);
  }
}

class FakeSystemControl implements SystemControl {
  final ran = <SystemCommand>[];

  /// Each level where it stands; missing ones are not known.
  final levels = <Level, int>{};
  List<SoundOutput> soundOutputs = const [];
  final used = <String>[];

  @override
  Future<void> run(SystemCommand command) async => ran.add(command);

  @override
  Future<int?> level(Level level) async => levels[level];

  @override
  Future<void> setLevel(Level level, int percent) async =>
      levels[level] = percent;

  @override
  Future<List<SoundOutput>> outputs() async => soundOutputs;

  @override
  Future<void> useOutput(String id) async => used.add(id);
}

class FakeOpener implements Opener {
  final opened = <String>[];

  /// What the OS will not open, as for a link no app takes.
  final refused = <String>{};

  @override
  bool open(String path) {
    opened.add(path);
    return !refused.contains(path);
  }

  final revealed = <String>[];

  @override
  void reveal(String path) => revealed.add(path);

  final adminRuns = <String>[];

  @override
  void openAsAdmin(String path) => adminRuns.add(path);

  final installShown = <String>[];

  @override
  void showInstallFolder(String path) => installShown.add(path);

  final openedWith = <String>[];

  @override
  void openWith(String path) => openedWith.add(path);

  final inspected = <String>[];

  @override
  void showProperties(String path) => inspected.add(path);

  final trashed = <String>[];

  @override
  Future<void> trash(String path) async => trashed.add(path);
}

/// Answers with [files] whatever folders it is asked about, and keeps
/// what it was asked.
class FakeFileCatalog implements FileCatalog {
  /// Whole paths; one that ends in a backslash is a folder.
  var files = <String>[];
  final scans = <List<String>>[];

  /// What was kept from the last time Watson ran, if anything.
  List<String>? kept;
  var forgotten = 0;

  /// The paths each [look] was asked about.
  final looks = <List<String>>[];

  /// A scan waits for this, when a test wants one under way.
  Completer<void>? hold;

  /// What a scan fails with, when it should.
  Exception? failure;

  @override
  Future<List<FileEntry>> scan(List<String> folders) async {
    scans.add(folders);
    if (failure case final failure?) throw failure;
    await hold?.future;
    return _entries(files);
  }

  /// Those of the paths asked about that are in [files], and what is
  /// in the ones that are folders.
  @override
  Future<List<FileEntry>> look(List<String> paths, List<String> folders) async {
    looks.add(paths);
    return _entries([
      for (final file in files)
        if (paths.any((path) => file == path || file.startsWith('$path\\')))
          file,
    ]);
  }

  @override
  Future<List<FileEntry>?> recall(List<String> folders) async =>
      kept == null ? null : _entries(kept!);

  @override
  void forget() => forgotten++;

  static List<FileEntry> _entries(List<String> paths) => [
    for (final path in paths)
      if (path.endsWith('\\'))
        _entry(path.substring(0, path.length - 1), isFolder: true)
      else
        _entry(path),
  ];

  static FileEntry _entry(String path, {bool isFolder = false}) {
    final slash = path.lastIndexOf('\\');
    return FileEntry(
      name: path.substring(slash + 1),
      folder: path.substring(0, slash),
      isFolder: isFolder,
    );
  }
}

class FakeWindowSwitcher implements WindowSwitcher {
  var open = <OpenWindow>[];

  /// Tab titles by the id of the window they are in.
  var tabTitles = <int, List<String>>{};

  int looks = 0;

  /// The windows whose tabs were asked for, each time.
  final asked = <List<int>>[];
  final focused = <int>[];
  final focusedTabs = <BrowserTab>[];

  /// Called before each look at the windows, for a test whose windows
  /// open as it goes; given how many looks there were before.
  void Function(int looks)? onLook;

  @override
  Future<List<OpenWindow>> windows() async {
    onLook?.call(looks);
    looks++;
    return open;
  }

  final placed = <(int, ScenePart, int)>[];

  @override
  Future<void> place(int windowId, ScenePart part, int screen) async =>
      placed.add((windowId, part, screen));

  /// What [whatOpens] answers, by target.
  var programs = <String, List<String>>{};

  /// Whether [whatOpens] fails, as on an OS that cannot say.
  var whatOpensFails = false;

  @override
  Future<List<String>> whatOpens(String target) async {
    if (whatOpensFails) throw PlatformException(code: 'unknown');
    return programs[target] ?? const [];
  }

  /// What [mayPlace] answers.
  var mayPlaceWindows = true;

  @override
  Future<bool> mayPlace() async => mayPlaceWindows;

  @override
  Future<List<BrowserTab>> tabs(List<OpenWindow> browsers) async {
    asked.add([for (final window in browsers) window.id]);
    return [
      for (final window in browsers)
        for (final (index, title)
            in (tabTitles[window.id] ?? const <String>[]).indexed)
          BrowserTab(window: window, index: index, title: title),
    ];
  }

  @override
  Future<void> focus(int windowId) async => focused.add(windowId);

  @override
  Future<void> focusTab(BrowserTab tab) async => focusedTabs.add(tab);

  final changed = <(int?, WindowChange)>[];

  /// Called on each [change], for a test that wants to know when.
  void Function()? onChange;

  @override
  Future<void> change(int? windowId, WindowChange change) async {
    onChange?.call();
    changed.add((windowId, change));
  }
}

/// Everything, or as good as: whatever [files] says, while [running].
class FakeFileFinder implements FileFinder {
  bool running = true;

  /// Null when it has gone since it said it was ready.
  List<FileEntry>? files = [];
  final asked = <List<String>>[];

  @override
  String name = 'Everything';

  @override
  String reach = 'on every disk';

  @override
  bool get ready => running;

  /// The kinds and folders-only of each ask.
  final filters = <(Set<String>, bool)>[];

  /// An ask waits for this, when a test wants one under way.
  Completer<void>? hold;

  @override
  Future<List<FileEntry>?> find(
    List<String> words,
    int limit, {
    Set<String> kinds = const {},
    bool folders = false,
  }) async {
    asked.add(words);
    filters.add((kinds, folders));
    await hold?.future;
    return files;
  }
}

/// London with British summer time, Tokyo, Kolkata and New York with
/// US summer time; loaded only once [loadIfWanted] has been asked.
class FakeZoneData implements ZoneData {
  bool loaded = false;
  bool _wanted = false;
  int loads = 0;

  static bool _summer(DateTime utc, DateTime starts, DateTime ends) =>
      !utc.isBefore(starts) && utc.isBefore(ends);

  static final _rules = <String, Duration Function(DateTime)>{
    'Europe/London': (utc) =>
        _summer(
          utc,
          DateTime.utc(utc.year, 3, 29, 1),
          DateTime.utc(utc.year, 10, 25, 1),
        )
        ? const Duration(hours: 1)
        : Duration.zero,
    'Asia/Tokyo': (_) => const Duration(hours: 9),
    'Asia/Kolkata': (_) => const Duration(hours: 5, minutes: 30),
    'America/New_York': (utc) =>
        _summer(
          utc,
          DateTime.utc(utc.year, 3, 8, 7),
          DateTime.utc(utc.year, 11, 1, 6),
        )
        ? const Duration(hours: -4)
        : const Duration(hours: -5),
  };

  @override
  List<String> get zones => loaded ? _rules.keys.toList() : const [];

  @override
  Duration? offsetAt(String zone, DateTime utc) =>
      loaded ? _rules[zone]?.call(utc) : null;

  @override
  void want() => _wanted = true;

  @override
  Future<bool> loadIfWanted() async {
    if (!_wanted || loaded) return false;
    loads++;
    return loaded = true;
  }
}

/// Answers with [xml], or fails as if offline while it is null.
class FakeRatesFeed implements RatesFeed {
  String? xml;
  int asked = 0;

  /// While set, the answer waits on it, as a slow network would.
  Completer<void>? slow;

  @override
  Future<String> latest() async {
    asked++;
    await slow?.future;
    return xml ?? (throw const SocketException('offline'));
  }
}

class FakeFolderPicker implements FolderPicker {
  /// What the user chooses next; null is closing the dialog.
  String? choice;

  /// The file chosen next, likewise.
  String? file;

  @override
  Future<String?> pick() async => choice;

  @override
  Future<String?> pickFile() async => file;
}

class FakeIconSource implements IconSource {
  /// What the OS has for each path; a path left out has no icon.
  final icons = <String, IconPixels>{};
  int loads = 0;

  /// The paths of each [load], in order.
  final asked = <List<String>>[];

  /// What a load fails with, when it should.
  Exception? failure;

  @override
  Future<List<IconPixels?>> load(List<String> paths) async {
    loads++;
    asked.add(paths);
    if (failure case final failure?) throw failure;
    return [for (final path in paths) icons[path]];
  }
}

class FakeAppCatalog implements AppCatalog {
  FakeAppCatalog(this.names);

  /// Changed by a test to stand for an app installed or removed.
  List<String> names;
  var scans = 0;

  /// A scan waits for this, when a test wants one under way.
  Completer<void>? hold;

  /// Where an app is, by name, for one not in the usual folder.
  var paths = <String, String>{};

  @override
  List<String> folders = const [];

  @override
  Future<List<AppEntry>> scan() async {
    scans++;
    await hold?.future;
    return [
      for (final name in names)
        AppEntry(name: name, path: paths[name] ?? 'C:\\apps\\$name.lnk'),
    ];
  }
}

/// Folders a test can say something happened in. Only those in
/// [watchable] can be watched; the rest are as Linux has them.
class FakeFolders {
  /// Null for any folder at all.
  Set<String>? watchable = const {};
  final _watched = <String, StreamController<FolderEvent>>{};

  /// The folders being watched now.
  List<String> get watched => [
    for (final entry in _watched.entries)
      if (entry.value.hasListener) entry.key,
  ];

  Stream<FolderEvent>? watch(String folder, {required bool recursive}) {
    if (!(watchable?.contains(folder) ?? true)) return null;
    return (_watched[folder] = StreamController<FolderEvent>()).stream;
  }

  void created(String folder, String path) =>
      _watched[folder]!.add(FolderEvent(path, created: true));

  void removed(String folder, String path) =>
      _watched[folder]!.add(FolderEvent(path, created: false));

  /// The OS stops telling of [folder].
  void fail(String folder) => _watched[folder]!.addError(StateError('lost'));
}

/// Prints [printed] for every run, or fails with [failure], and keeps
/// what it was asked to run.
class FakeScriptRunner implements ScriptRunner {
  /// What a run prints; given the query.
  String Function(String query) printed = (query) => '';
  String? failure;

  /// What a run fails with that is no failure of the script's.
  Exception? surprise;

  /// How many runs were told to stop.
  int stops = 0;

  /// When set, a run does not end until it completes.
  Completer<void>? hold;

  /// When set, a run prints what this gives, a piece at a time, and
  /// ends when it ends. What it printed is what [printed] gives only
  /// when nothing came. Broadcast, for more than one run.
  Stream<String>? feed;

  /// When set, a run with a [feed] is ended for running too long once
  /// the feed ends, as the real runner ends it at its time.
  bool timesOut = false;

  /// How many times a run gave its lines so far.
  int linesGiven = 0;

  /// Each run, as the program, its arguments and the query.
  final runs = <List<String>>[];

  /// How long each run was allowed.
  final timeouts = <Duration>[];

  @override
  Future<String> run(
    String program,
    List<String> arguments, {
    required String query,
    required Duration timeout,
    Future<void>? stop,
    bool Function(String printed)? onLines,
  }) async {
    runs.add([program, ...arguments, query]);
    timeouts.add(timeout);
    final ended = Completer<void>();
    var stopped = false;
    unawaited(
      stop?.then((_) {
        stopped = true;
        stops++;
        if (!ended.isCompleted) ended.complete();
      }),
    );
    if (feed case final feed?) {
      var printed = '';
      var wanted = onLines != null;
      final listening = feed.listen(
        (piece) {
          if (stopped) return;
          printed += piece;
          final end = printed.lastIndexOf('\n');
          if (wanted && piece.contains('\n')) {
            linesGiven++;
            wanted = onLines!(printed.substring(0, end + 1));
          }
        },
        onDone: () {
          if (!ended.isCompleted) ended.complete();
        },
      );
      await ended.future;
      await listening.cancel();
      if (stopped) throw const ScriptFailure('Stopped.');
      if (timesOut) throw ScriptTimedOut(timeout);
      if (printed.isNotEmpty) return printed;
    }
    await hold?.future;
    if (surprise case final surprise?) throw surprise;
    if (failure case final failure?) throw ScriptFailure(failure);
    return printed(query);
  }
}

/// Publishes [manifest], or nothing, and keeps what was fetched and
/// installed.
class FakeUpdates implements UpdateFeed, UpdateInstaller {
  /// What is published; null is no release at all.
  String? manifest_;

  /// Why a download fails, when it should.
  String? downloadFailure;

  /// Something nobody planned for, thrown by the next look or download.
  Exception? surprise;
  int looks = 0;
  final downloaded = <String>[];
  final installed = <String>[];

  /// Publishes [version] for Windows.
  void publish(String version) => manifest_ =
      '{"version": "$version", "platforms": {"windows-x64": {"url": '
      '"https://github.com/William-Long-II/watson/releases/download/'
      'v$version/Watson-$version-setup.exe", "sha256": "${'ab' * 32}"}}}';

  @override
  Future<String> manifest() async {
    looks++;
    if (surprise case final surprise?) throw surprise;
    return manifest_ ??
        (throw const UpdateFailure('No release has been published yet.'));
  }

  @override
  Future<String> download(
    Release release, {
    void Function(double done)? onProgress,
  }) async {
    if (downloadFailure case final failure?) throw UpdateFailure(failure);
    if (surprise case final surprise?) throw surprise;
    downloaded.add(release.url);
    onProgress?.call(1);
    return 'C:\\data\\updates\\setup-${release.version}.exe';
  }

  @override
  Future<void> install(String path) async => installed.add(path);
}

/// Everything a test needs in place of the real machine.
class Fakes {
  Fakes({
    List<String> apps = const [],
    DateTime Function()? now,
    Directory? clipboardImages,
    File? clipboardFile,
    File? settingsFile,
    File? usageFile,
  }) : _now = now,
       catalog = FakeAppCatalog(apps),
       settings = settingsFile == null
           ? (SettingsStore()..write(const Settings(webOffer: false)))
           : SettingsStore(file: settingsFile),
       usage = UsageStore(file: usageFile, now: now),
       history = ClipboardHistory(
         file: clipboardFile,
         images: clipboardImages,
         now: now,
       ),
       notes = NoteStore(memory: true, now: now);

  final window = FakeBarWindow();
  final opener = FakeOpener();
  final system = FakeSystemControl();
  final ratesFeed = FakeRatesFeed();
  late final rates = CurrencyRates(feed: ratesFeed, now: _now);

  /// How many screens the bar sees.
  int screens = 1;

  /// How the locale the bar sees writes dates.
  DateOrder dateOrder = DateOrder.dayMonthYear;

  final zones = FakeZoneData();

  /// The emoji and symbols the bar finds: those Watson ships.
  EmojiTable emoji = shippedEmoji;
  final clipboard = FakeClipboard();
  final icons = FakeIconSource();
  final signIn = FakeSignInLaunch();
  final files = FakeFileCatalog();
  final watching = FakeFolders();
  final folders = FakeFolderPicker();
  final switcher = FakeWindowSwitcher();
  final scripts = FakeScriptRunner();
  final updates = FakeUpdates();
  final keys = FakeKeyStore();
  final desktop = FakeDesktop();
  final asker = FakeAsker();

  /// The keyboard watch, on a system that has one; none unless a test
  /// gives it.
  FakeKeyWatch? keyWatch;

  /// The files and folders a scene is told are there. One whose name
  /// has a dot in it is a file.
  final existing = <String>{};

  /// Without the web search offered for everything, so a test about
  /// apps sees only apps; web tests write their own settings. A test
  /// that gives a settings file has them read from it instead.
  final SettingsStore settings;

  /// Keeps nothing unless a test gives it a file.
  IconStore iconStore = IconStore();
  final FakeAppCatalog catalog;
  final DateTime Function()? _now;
  final UsageStore usage;
  final ClipboardHistory history;
  final NoteStore notes;

  /// What finds files across the disk, when a test has one.
  FileFinder? finder;

  /// The browser profiles found, and what each of their files gives,
  /// by path; a file not here is not there.
  final browserProfiles = <BrowserProfile>[];
  final browserFiles = <String, PagesRead>{};

  /// When every browser file last changed, and how many were read.
  DateTime browserFilesChanged = DateTime(2026);
  int browserReads = 0;

  /// When set, each browser file is read only once it completes.
  Completer<void>? browserHold;

  Future<PagesRead?> _readBrowserFile(
    BrowserFamily family,
    String file, {
    required bool bookmarks,
    required bool history,
  }) async {
    browserReads++;
    await browserHold?.future;
    final pages = browserFiles[file];
    return (
      bookmarks: bookmarks ? pages?.bookmarks ?? const [] : <BrowserPage>[],
      history: history ? pages?.history ?? const [] : <BrowserPage>[],
    );
  }

  List<Override> get overrides => [
    fileFinderProvider.overrideWithValue(finder),
    barWindowProvider.overrideWithValue(window),
    openerProvider.overrideWithValue(opener),
    systemControlProvider.overrideWithValue(system),
    currencyRatesProvider.overrideWithValue(rates),
    screenCountProvider.overrideWithValue(() => screens),
    dateOrderProvider.overrideWithValue(dateOrder),
    zoneDataProvider.overrideWithValue(zones),
    emojiTableProvider.overrideWith((ref) async => emoji),
    clipboardProvider.overrideWithValue(clipboard),
    iconSourceProvider.overrideWithValue(icons),
    iconStoreProvider.overrideWithValue(iconStore),
    appCatalogProvider.overrideWithValue(catalog),
    usageStoreProvider.overrideWithValue(usage),
    clipboardHistoryProvider.overrideWithValue(history),
    settingsStoreProvider.overrideWithValue(settings),
    signInLaunchProvider.overrideWithValue(signIn),
    fileCatalogProvider.overrideWithValue(files),
    watchFolderProvider.overrideWithValue(watching.watch),
    folderPickerProvider.overrideWithValue(folders),
    windowSwitcherProvider.overrideWithValue(switcher),
    browsersSourceProvider.overrideWith(
      (ref) => BrowsersSource(
        () => browserProfiles,
        read: _readBrowserFile,
        changed: (file) =>
            browserFiles.containsKey(file) ? browserFilesChanged : null,
      ),
    ),
    noteStoreProvider.overrideWithValue(notes),
    userFoldersProvider.overrideWithValue(
      const UserFolders(
        home: 'C:\\Users\\sam',
        usual: ['C:\\Users\\sam\\Documents', 'C:\\Users\\sam\\Desktop'],
      ),
    ),
    dataFolderProvider.overrideWithValue('C:\\data'),
    sceneGapProvider.overrideWithValue(Duration.zero),
    sceneCloseWaitProvider.overrideWithValue(Duration.zero),
    scenePlacerProvider.overrideWithValue(
      (switcher) => ScenePlacer(switcher, wait: (_) async {}),
    ),
    scriptRunnerProvider.overrideWithValue(scripts),
    updateFeedProvider.overrideWithValue(updates),
    updateInstallerProvider.overrideWithValue(updates),
    scriptPauseProvider.overrideWithValue(Duration.zero),
    keyStoreProvider.overrideWithValue(keys),
    desktopProvider.overrideWithValue(desktop),
    sceneStartSettleProvider.overrideWithValue(Duration.zero),
    askerProvider.overrideWithValue(asker),
    keyWatchProvider.overrideWithValue(keyWatch),
    pathKindProvider.overrideWithValue(
      (path) => !existing.contains(path)
          ? PathKind.missing
          : path.split('\\').last.contains('.')
          ? PathKind.file
          : PathKind.folder,
    ),
    if (_now case final now?) nowProvider.overrideWithValue(now),
  ];
}

/// Waits, up to two seconds, until [path]'s icon is shown. Icons are
/// decoded by the engine in its own time, which no event queue covers.
Future<void> untilIcon(ProviderContainer container, String path) async {
  for (var tries = 0; tries < 100; tries++) {
    if (container.read(iconsProvider).containsKey(path)) return;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

/// A keyboard watch a test types into with [type], [back] and [reset].
class FakeKeyWatch implements KeyWatch {
  final _keys = StreamController<TypedKey>.broadcast(sync: true);

  /// Whether the keyboard is being watched, and each time that was
  /// asked for.
  bool watching = false;
  final asked = <bool>[];

  /// What it was asked to replace.
  final replaced = <({int after, int erase, String text})>[];

  /// What each replacement answers, and what turning it on does.
  bool replaces = true;
  bool starts = true;
  int _number = 0;

  /// Types each character of [text] as one key.
  void type(String text) {
    for (final rune in text.runes) {
      _keys.add(KeyTyped(String.fromCharCode(rune), ++_number));
    }
  }

  void back() {
    _number++;
    _keys.add(const KeyBack());
  }

  void reset() {
    _number++;
    _keys.add(const KeysReset());
  }

  @override
  Stream<TypedKey> get keys => _keys.stream;

  @override
  Future<bool> watch(bool on) async {
    asked.add(on);
    watching = on && starts;
    return !on || starts;
  }

  @override
  Future<bool> replace({
    required int after,
    required int erase,
    required String text,
  }) async {
    replaced.add((after: after, erase: erase, text: text));
    return replaces;
  }
}

/// Keeps secrets in memory; [failure], when set, is thrown on keeping
/// or forgetting.
class FakeKeyStore implements KeyStore {
  final kept = <String, String>{};
  KeyStoreFailure? failure;

  /// When set, each read waits until it completes.
  Completer<void>? hold;

  /// When set, each write and delete waits until it completes, as one
  /// does while a keyring asks to be unlocked.
  Completer<void>? holdChanges;

  @override
  Future<String?> read(String name) async {
    await hold?.future;
    return kept[name];
  }

  @override
  Future<void> write(String name, String secret) async {
    await holdChanges?.future;
    if (failure case final failure?) throw failure;
    kept[name] = secret;
  }

  @override
  Future<void> delete(String name) async {
    await holdChanges?.future;
    if (failure case final failure?) throw failure;
    kept.remove(name);
  }
}

/// Answers only as a test says, through [answering].
class FakeAsker implements Asker {
  final asked =
      <({AiService service, String key, String model, String words})>[];

  /// The answer to the last question, for the test to add to and close.
  // ignore: close_sinks
  StreamController<AskPart>? answering;

  /// How many questions were let go of before they ended.
  int cancelled = 0;

  @override
  Stream<AskPart> ask(
    AiService service, {
    required String key,
    required String model,
    required String words,
  }) {
    asked.add((service: service, key: key, model: model, words: words));
    answering = StreamController<AskPart>(onCancel: () => cancelled++);
    return answering!.stream;
  }
}

/// The emoji table Watson ships, read once for every test.
final shippedEmoji = EmojiTable.parse(File(emojiTableAsset).readAsStringSync());
