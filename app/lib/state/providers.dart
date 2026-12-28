import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../apps/apps_source.dart';
import '../ask/ask_source.dart';
import '../ask/asker.dart';
import '../browsers/browser_profiles.dart';
import '../browsers/browsers_source.dart';
import '../calc/calculator_source.dart';
import '../calc/currency_rates.dart';
import '../calc/dates.dart';
import '../calc/zones.dart';
import '../clipboard/clipboard_history.dart';
import '../commands/commands_source.dart';
import '../commands/sound_outputs.dart';
import '../emoji/emoji_source.dart';
import '../emoji/emoji_table.dart';
import '../files/files_source.dart';
import '../files/folder_watch.dart';
import '../files/recent_files.dart';
import '../notes/note_store.dart';
import '../notes/notes_source.dart';
import '../platform/platform.dart';
import '../search/engine.dart';
import '../scenes/scene.dart';
import '../scenes/scene_placer.dart';
import '../scenes/scene_runs.dart';
import '../scenes/scene_starter.dart';
import '../scenes/scenes_source.dart';
import '../scripts/scripts_source.dart';
import '../search/keywords.dart';
import '../snippets/snippet_typer.dart';
import '../snippets/snippets_source.dart';
import '../switcher/windows_source.dart';
import '../search/usage.dart';
import '../timings.dart';
import '../web/web_source.dart';
import 'action_runner.dart';
import 'icon_store.dart';
import 'settings.dart';
import 'settings_sync.dart';
import 'update_controller.dart';

// The operating system and the disk. `main` supplies the real ones and
// tests supply fakes; nothing has a default, so a test cannot touch the
// real machine by forgetting an override.

final barWindowProvider = Provider<BarWindow>(
  (ref) => throw UnimplementedError('barWindowProvider has no override'),
);

final openerProvider = Provider<Opener>(
  (ref) => throw UnimplementedError('openerProvider has no override'),
);

final systemControlProvider = Provider<SystemControl>(
  (ref) => throw UnimplementedError('systemControlProvider has no override'),
);

final clipboardProvider = Provider<TextClipboard>(
  (ref) => throw UnimplementedError('clipboardProvider has no override'),
);

final iconSourceProvider = Provider<IconSource>(
  (ref) => throw UnimplementedError('iconSourceProvider has no override'),
);

final iconStoreProvider = Provider<IconStore>(
  (ref) => throw UnimplementedError('iconStoreProvider has no override'),
);

final appCatalogProvider = Provider<AppCatalog>(
  (ref) => throw UnimplementedError('appCatalogProvider has no override'),
);

final usageStoreProvider = Provider<UsageStore>(
  (ref) => throw UnimplementedError('usageStoreProvider has no override'),
);

final settingsStoreProvider = Provider<SettingsStore>(
  (ref) => throw UnimplementedError('settingsStoreProvider has no override'),
);

/// Settings kept in step through a folder. Until overridden, what it
/// knows lasts only while Watson runs.
final settingsSyncProvider = Provider<SettingsSync>((ref) => SettingsSync());

final signInLaunchProvider = Provider<SignInLaunch>(
  (ref) => throw UnimplementedError('signInLaunchProvider has no override'),
);

/// Where secrets such as a service's key are kept: the OS's own store.
final keyStoreProvider = Provider<KeyStore>(
  (ref) => throw UnimplementedError('keyStoreProvider has no override'),
);

/// Whether the screen is locked, and the OS's notifications.
final desktopProvider = Provider<Desktop>(
  (ref) => throw UnimplementedError('desktopProvider has no override'),
);

/// Whether the OS lets Watson show notifications; asked again each
/// time the Scenes page opens, as the user may have allowed it since.
final notificationsAllowedProvider = FutureProvider.autoDispose<bool>((
  ref,
) async {
  try {
    return await ref.read(desktopProvider).notificationsAllowed();
  } on Exception {
    return true;
  }
});

/// The screens connected now, for choosing one a scene starts with;
/// looked at again as they change.
final screensProvider = FutureProvider.autoDispose<List<Screen>>((ref) async {
  final events = ref.watch(barWindowProvider).events.listen((event) {
    if (event is ScreensChanged) ref.invalidateSelf();
  });
  ref.onDispose(events.cancel);
  try {
    return await ref.read(desktopProvider).screens();
  } on Exception {
    return const [];
  }
});

/// What this computer knows of the scenes that start by themselves.
/// Until overridden, it lasts only while Watson runs.
final startRecordProvider = Provider<StartRecord>((ref) => StartRecord());

/// How long Watson waits, after it starts, the computer wakes or the
/// screen is unlocked, before starting a scene that is due.
final sceneStartSettleProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 10),
);

/// Where the app keeps its files, for "Open" in Settings.
final dataFolderProvider = Provider<String>(
  (ref) => throw UnimplementedError('dataFolderProvider has no override'),
);

final clipboardHistoryProvider = Provider<ClipboardHistory>(
  (ref) => throw UnimplementedError('clipboardHistoryProvider has no override'),
);

final clipboardMarksProvider = Provider((ref) => ClipboardMarks());

final fileCatalogProvider = Provider<FileCatalog>(
  (ref) => throw UnimplementedError('fileCatalogProvider has no override'),
);

/// Tells of what comes and goes in a folder. Until overridden no
/// folder can be watched, and each is looked through on a timer.
final watchFolderProvider = Provider<WatchFolder>(
  (ref) =>
      (folder, {required recursive}) => null,
);

/// Has a frame drawn and answers whether it reached the screen in the
/// time given. Null where a stopped window is not looked for.
final frameProbeProvider = Provider<Future<bool> Function(Duration)?>(
  (ref) => null,
);

final userFoldersProvider = Provider<UserFolders>(
  (ref) => throw UnimplementedError('userFoldersProvider has no override'),
);

final noteStoreProvider = Provider<NoteStore>(
  (ref) => throw UnimplementedError('noteStoreProvider has no override'),
);

/// Where notes are kept: the folder chosen in [settings], or one of
/// Watson's own in [dataFolder].
String notesFolderOf(Settings settings, String dataFolder) =>
    settings.notesFolder ?? '$dataFolder${Platform.pathSeparator}notes';

final notesFolderProvider = Provider<String>(
  (ref) =>
      notesFolderOf(ref.watch(settingsProvider), ref.watch(dataFolderProvider)),
);

final windowSwitcherProvider = Provider<WindowSwitcher>(
  (ref) => throw UnimplementedError('windowSwitcherProvider has no override'),
);

final scriptRunnerProvider = Provider<ScriptRunner>(
  (ref) => throw UnimplementedError('scriptRunnerProvider has no override'),
);

/// The last number copied from the calculator, for `ans`; kept while
/// Watson runs.
final lastAnswerProvider = Provider((ref) => LastAnswer());

class LastAnswer {
  double? value;
}

final zoneDataProvider = Provider<ZoneData>(
  (ref) => throw UnimplementedError('zoneDataProvider has no override'),
);

/// The emoji and symbols, read from the app's assets once and kept for
/// as long as Watson runs; empty until read, or if they cannot be.
final emojiTableProvider = FutureProvider<EmojiTable>((ref) async {
  try {
    return EmojiTable.parse(await rootBundle.loadString(emojiTableAsset));
  } on Object {
    return EmojiTable.empty;
  }
});

const emojiTableAsset = 'assets/emoji/table.txt';

final currencyRatesProvider = Provider<CurrencyRates>(
  (ref) => throw UnimplementedError('currencyRatesProvider has no override'),
);

final updateFeedProvider = Provider<UpdateFeed>(
  (ref) => throw UnimplementedError('updateFeedProvider has no override'),
);

final updateInstallerProvider = Provider<UpdateInstaller>(
  (ref) => throw UnimplementedError('updateInstallerProvider has no override'),
);

/// Whether a newer Watson is fetched by the user from its page: true
/// for a copy a package manager put in place, which cannot replace
/// itself.
final updateByHandProvider = Provider<bool>((ref) => false);

/// Which build of a release this copy takes, as the manifest names it.
final updatePlatformProvider = Provider<String>((ref) => 'windows-x64');

final folderPickerProvider = Provider<FolderPicker>(
  (ref) => throw UnimplementedError('folderPickerProvider has no override'),
);

/// The time now; a test puts its own clock here.
final nowProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// How the user's locale writes a date's numbers.
final dateOrderProvider = Provider<DateOrder>(
  (ref) => DateOrder.of(Platform.localeName),
);

/// What is at a path: a file, a folder or nothing.
final pathKindProvider = Provider<PathKind Function(String)>(
  (ref) =>
      (path) => switch (FileSystemEntity.typeSync(path)) {
        FileSystemEntityType.notFound => PathKind.missing,
        FileSystemEntityType.directory => PathKind.folder,
        _ => PathKind.file,
      },
);

/// How long a scene waits between one thing it opens and the next,
/// so their windows come up in order.
final sceneGapProvider = Provider<Duration>(
  (ref) => const Duration(milliseconds: 150),
);

/// Whether the OS lets Watson move other apps' windows; asked again each
/// time the Scenes page opens, as the user may have allowed it since.
final mayPlaceWindowsProvider = FutureProvider.autoDispose<bool>((ref) async {
  try {
    return await ref.read(windowSwitcherProvider).mayPlace();
  } on Exception {
    return true;
  }
});

/// Makes the placer for one run of a scene; tests make one that does not
/// wait on the clock.
final scenePlacerProvider = Provider<ScenePlacer Function(WindowSwitcher)>(
  (ref) => ScenePlacer.new,
);

/// The windows the scenes opened since Watson started.
final sceneRunsProvider = Provider<SceneRuns>((ref) => SceneRuns());

/// A scene started by hand or by itself less than this long ago is not
/// started again by itself.
const sceneStartGap = Duration(minutes: 15);

/// Starts scenes at the times set for them and as their screens
/// connect; see [SceneStarter]. Begun
/// by `BarController.start`.
final sceneStarterProvider = Provider<SceneStarter>((ref) {
  final now = ref.watch(nowProvider);
  final starter = SceneStarter(
    record: ref.watch(startRecordProvider),
    desktop: ref.watch(desktopProvider),
    now: now,
    start: (scene) => ref.read(actionRunnerProvider).startScene(scene),
    busy: (scene) =>
        ref.read(sceneRunsProvider).busy(scene, now(), sceneStartGap),
    settle: ref.watch(sceneStartSettleProvider),
  );
  void take(Settings settings) => starter.update(
    scenes: settings.scenes,
    starts: settings.sceneStarts,
    screens: settings.screenStarts,
    on: settings.sceneStartsOn,
  );
  take(ref.read(settingsProvider));
  ref.listen(settingsProvider, (_, settings) => take(settings));
  final events = ref.watch(barWindowProvider).events.listen(starter.onEvent);
  ref.onDispose(() {
    events.cancel();
    starter.dispose();
  });
  return starter;
});

/// The keyboard watch that lets snippets expand as they are typed in
/// any app; null on a system Watson cannot watch it on.
final keyWatchProvider = Provider<KeyWatch?>((ref) => null);

/// Puts snippets in place of their keywords as they are typed in any
/// app, while that is on; see [SnippetTyper]. Begun by
/// `BarController.start`; null where [keyWatchProvider] is.
final snippetTyperProvider = Provider<SnippetTyper?>((ref) {
  final watch = ref.watch(keyWatchProvider);
  if (watch == null) return null;
  final typer = SnippetTyper(
    watch: watch,
    now: ref.watch(nowProvider),
    clipboard: () => ref.read(clipboardProvider).read(),
  );
  void take(Settings settings) => typer.update(
    on: settings.typedSnippets,
    prefix: settings.snippetPrefix,
    snippets: settings.snippets,
  );
  take(ref.read(settingsProvider));
  ref.listen(settingsProvider, (_, settings) => take(settings));
  ref.onDispose(typer.dispose);
  return typer;
});

/// How long after asking a scene's windows to close they are looked at
/// again: an app with unsaved work asks first, and the rest take a
/// moment to go.
final sceneCloseWaitProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 2),
);

/// How long typing rests before a script is run for it.
final scriptPauseProvider = Provider<Duration>(
  (ref) => const Duration(milliseconds: 200),
);

/// Sends questions to the AI the user chose.
final askerProvider = Provider<Asker>(
  (ref) => throw UnimplementedError('askerProvider has no override'),
);

/// The key kept for each AI service; null when there is none, or it
/// cannot be read. Read again once a key is saved or removed.
final savedKeyProvider = FutureProvider.family<String?, AiService>((
  ref,
  service,
) async {
  try {
    final key = await ref.watch(keyStoreProvider).read(service.keyName);
    return key == null || key.isEmpty ? null : key;
  } on Exception {
    return null;
  }
});

/// The user's key for the AI service chosen, with that service; null
/// while asking is off, or there is none.
final askKeyProvider = FutureProvider<AskKey?>((ref) async {
  final on = ref.watch(settingsProvider.select((s) => s.askAi));
  final service = ref.watch(settingsProvider.select((s) => s.askService));
  if (!on) return null;
  final key = await ref.watch(savedKeyProvider(service).future);
  return key == null ? null : (service: service, key: key);
});

typedef AskKey = ({AiService service, String key});

final askSourceProvider = Provider<AskSource>(
  (ref) => AskSource(ref.watch(askerProvider)),
);

/// The Settings section to open at, once; see `BarController.openSettings`.
final settingsOpenAtProvider = Provider((ref) => SettingsOpenAt());

class SettingsOpenAt {
  /// The name of the section, taken by the Settings page as it opens.
  String? section;

  String? take() {
    final taken = section;
    section = null;
    return taken;
  }
}

final timingsProvider = Provider<Timings>((ref) => const Timings.off());

final appsSourceProvider = Provider<AppsSource>(
  (ref) => AppsSource(ref.watch(appCatalogProvider)),
);

final scriptsSourceProvider = Provider<ScriptsSource>(
  (ref) => ScriptsSource(
    ref.watch(scriptRunnerProvider),
    home: ref.watch(userFoldersProvider).home,
    pause: ref.watch(scriptPauseProvider),
  ),
);

/// How many screens there are, asked afresh each time; 0 when the
/// platform does not say.
final screenCountProvider = Provider<int Function()>(
  (ref) =>
      () => PlatformDispatcher.instance.displays.length,
);

final soundOutputsProvider = Provider<SoundOutputs>(
  (ref) => SoundOutputs(ref.watch(systemControlProvider)),
);

final windowsSourceProvider = Provider<WindowsSource>(
  (ref) => WindowsSource(
    ref.watch(windowSwitcherProvider),
    screens: ref.watch(screenCountProvider),
  ),
);

/// Finds the profiles of the browsers on this computer, each time it
/// is called. None until the app says where to look, so a test never
/// reads the browsers of whoever runs it.
final browserProfilesProvider = Provider<List<BrowserProfile> Function()>(
  (ref) =>
      () => const [],
);

final browsersSourceProvider = Provider<BrowsersSource>(
  (ref) => BrowsersSource(ref.watch(browserProfilesProvider)),
);

/// What finds files across the disk where the OS has such a thing; the
/// walk of the chosen folders where it has not.
final fileFinderProvider = Provider<FileFinder?>((ref) => null);

final filesSourceProvider = Provider<FilesSource>(
  (ref) => FilesSource(
    ref.watch(fileCatalogProvider),
    home: ref.watch(userFoldersProvider).home,
    finder: ref.watch(fileFinderProvider),
    recents: ref.watch(recentFilesProvider),
  ),
);

/// The OS's record of files opened lately, where it keeps one.
final recentFilesProvider = Provider<RecentFiles?>((ref) => null);

/// The folders files are looked for in: the user's choice, or the
/// usual ones until they make one.
final fileFoldersProvider = Provider<List<String>>(
  (ref) =>
      ref.watch(settingsProvider.select((s) => s.fileFolders)) ??
      ref.watch(userFoldersProvider).usual,
);

final searchEngineProvider = Provider<SearchEngine>((ref) {
  final keywords = ref.watch(settingsProvider.select((s) => s.keywords));
  // These two outlive the engine, with what they have found.
  final windows = ref.watch(windowsSourceProvider)
    ..keyword = keywords[Keyword.windows];
  final files = ref.watch(filesSourceProvider)
    ..keyword = keywords[Keyword.files];
  final browsers = ref.watch(browsersSourceProvider)
    ..keyword = keywords[Keyword.history]
    ..bookmarks = ref.watch(settingsProvider.select((s) => s.bookmarks))
    ..history = ref.watch(settingsProvider.select((s) => s.browserHistory));
  final scripts = ref.watch(scriptsSourceProvider)
    ..commands = ref.watch(settingsProvider.select((s) => s.scripts));
  final askOn = ref.watch(settingsProvider.select((s) => s.askAi));
  final askService = ref.watch(settingsProvider.select((s) => s.askService));
  // While the key is read again, the last one read is still given: it
  // is used only for the service it belongs to, and only while on.
  final askKey = switch (ref.watch(askKeyProvider).value) {
    (:final service, :final key) when askOn && service == askService => key,
    _ => null,
  };
  final ask = ref.watch(askSourceProvider)
    ..keyword = keywords[Keyword.ask]
    ..service = askService
    ..model = ref.watch(settingsProvider.select((s) => s.askModelOrStandard))
    ..key = askKey;
  // Turned off, or its key removed, while a question was on its way.
  if (askKey == null) ask.cancel();
  return SearchEngine(
    [
      CalculatorSource(
        now: ref.watch(nowProvider),
        dateOrder: ref.watch(dateOrderProvider),
        zones: ref.watch(zoneDataProvider),
        lastAnswer: () => ref.read(lastAnswerProvider).value,
        currency: ref.watch(settingsProvider.select((s) => s.currencyRates))
            ? ref.watch(currencyRatesProvider)
            : null,
      ),
      scripts,
      if (askKey != null) ask,
      if (ref.watch(settingsProvider.select((s) => s.clipboardHistory)))
        ClipboardSource(
          ref.watch(clipboardHistoryProvider),
          marks: ref.watch(clipboardMarksProvider),
          images: ref.watch(settingsProvider.select((s) => s.clipboardImages)),
          files: ref.watch(settingsProvider.select((s) => s.clipboardFiles)),
          keyword: keywords[Keyword.clipboard],
        ),
      SnippetsSource(
        ref.watch(settingsProvider.select((s) => s.snippets)),
        keyword: keywords[Keyword.snippets],
      ),
      EmojiSource(ref.watch(emojiTableProvider).value ?? EmojiTable.empty),
      ScenesSource(
        ref.watch(settingsProvider.select((s) => s.scenes)),
        keyword: keywords[Keyword.scenes],
        closable: (scene) =>
            ref.read(sceneRunsProvider).closable(scene, windows.known),
      ),
      ref.watch(appsSourceProvider),
      if (ref.watch(settingsProvider.select((s) => s.openWindows))) windows,
      if (ref.watch(settingsProvider.select((s) => s.files))) files,
      browsers,
      NotesSource(
        ref.watch(noteStoreProvider),
        keyword: keywords[Keyword.notes],
      ),
      CommandsSource(
        clipboardHistory: ref.watch(
          settingsProvider.select((s) => s.clipboardHistory),
        ),
        openWindows: ref.watch(settingsProvider.select((s) => s.openWindows)),
        files: ref.watch(settingsProvider.select((s) => s.files)),
        browserHistory: ref.watch(
          settingsProvider.select((s) => s.browserHistory),
        ),
        keywords: keywords,
        screens: ref.watch(screenCountProvider),
        outputs: () => ref.read(soundOutputsProvider).known,
        update: ref.watch(
          updateProvider.select(
            (state) => switch (state) {
              UpdateAvailable(:final release) => release.version,
              UpdateFailed(:final release?) => release.version,
              _ => null,
            },
          ),
        ),
      ),
      WebSource(
        searches: ref.watch(settingsProvider.select((s) => s.webSearches)),
        offerForAnything: ref.watch(settingsProvider.select((s) => s.webOffer)),
        lists: keywords.all,
      ),
    ],
    ref.watch(usageStoreProvider),
    rankByUse: ref.watch(settingsProvider.select((s) => s.rankByUse)),
  );
});
