import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../calc/expression.dart';
import '../clipboard/unrecorded_apps.dart';
import '../emoji/emoji_source.dart';
import '../files/file_catalog.dart';
import '../files/folder_watch.dart';
import '../notes/note_store.dart';
import '../scenes/scene.dart';
import '../platform/platform.dart';
import '../scripts/scripts_source.dart';
import '../search/keywords.dart';
import '../search/result.dart';
import '../snippets/snippet.dart';
import '../version.dart';
import 'action_runner.dart';
import 'diagnostics.dart';
import 'icons.dart';
import 'providers.dart';
import 'settings.dart';
import 'settings_file.dart';
import 'settings_sync.dart';
import 'update_controller.dart';

/// Which of the window's faces is up.
enum BarPage { search, settings, note, welcome }

/// A snippet whose `{input:NAME}` fields the bar is asking for, one at
/// a time, before it is pasted.
class SnippetFill {
  const SnippetFill({
    required this.snippet,
    required this.id,
    required this.template,
    required this.fields,
    required this.cameFrom,
    this.values = const [],
  });

  /// The snippet's name, to say what is being filled in.
  final String snippet;

  /// The snippet's row, highlighted again if the user stops.
  final String id;
  final String template;

  /// Each name asked for, once, in order; see `snippetInputs`.
  final List<String> fields;

  /// What was typed for each field asked so far.
  final List<String> values;

  /// The query that found the snippet, put back if the user stops.
  final String cameFrom;

  /// The field being asked for now.
  String get field => fields[values.length];

  bool get last => values.length == fields.length - 1;

  SnippetFill filled(String value) => SnippetFill(
    snippet: snippet,
    id: id,
    template: template,
    fields: fields,
    cameFrom: cameFrom,
    values: [...values, value],
  );

  Map<String, String> get inputs => Map.fromIterables(fields, values);
}

/// What the bar is showing.
class BarState {
  BarState({
    this.query = '',
    this.sections = const [],
    this.selected = 0,
    this.indexing = true,
    this.hotkey = Hotkey.altSpace,
    this.hotkeyTaken = false,
    this.lastShown,
    this.visible = false,
    this.page = BarPage.search,
    this.appCount = 0,
    this.fileCount = 0,
    this.filesScanning = false,
    this.note,
    this.noteText = '',
    this.filling,
    this.sync = const (folder: null, problem: null),
  }) : results = [for (final section in sections) ...section.results];

  final String query;
  final List<ResultSection> sections;

  /// The folder settings are kept in step through, and what is wrong
  /// with it; see [SettingsSync].
  final SyncStatus sync;

  /// Every row of [sections] in order, which is what the highlight and
  /// the arrow keys move through.
  final List<SearchResult> results;

  /// Index into [results] of the highlighted row, or -1 when none is:
  /// a word typed without `:` whose first row is a symbol, so Enter
  /// pastes nothing until a row is chosen.
  final int selected;

  /// True until the first scan of the sources finishes.
  final bool indexing;

  final Hotkey hotkey;

  /// True when another app holds [hotkey], so it cannot open the bar.
  final bool hotkeyTaken;

  /// The most recent time the bar came on screen.
  final BarShown? lastShown;

  /// False from the moment the bar starts closing until it is next shown.
  final bool visible;

  final BarPage page;

  /// How many apps are known.
  final int appCount;

  /// How many files and folders the last look through found, and
  /// whether another is under way.
  final int fileCount;
  final bool filesScanning;

  /// On the note page: the note being written in, null while it is new
  /// and not yet kept, and what it says now.
  final Note? note;
  final String noteText;

  /// The snippet whose fields are being asked for, if one is: the
  /// field then takes what is typed instead of searching.
  final SnippetFill? filling;

  static const _keep = Object();

  SearchResult? get selectedResult =>
      selected >= 0 && selected < results.length ? results[selected] : null;

  BarState copyWith({
    String? query,
    List<ResultSection>? sections,
    int? selected,
    bool? indexing,
    Hotkey? hotkey,
    bool? hotkeyTaken,
    BarShown? lastShown,
    bool? visible,
    BarPage? page,
    int? appCount,
    int? fileCount,
    bool? filesScanning,
    Object? note = _keep,
    String? noteText,
    Object? filling = _keep,
    SyncStatus? sync,
  }) {
    return BarState(
      sync: sync ?? this.sync,
      query: query ?? this.query,
      sections: sections ?? this.sections,
      selected: selected ?? this.selected,
      indexing: indexing ?? this.indexing,
      hotkey: hotkey ?? this.hotkey,
      hotkeyTaken: hotkeyTaken ?? this.hotkeyTaken,
      lastShown: lastShown ?? this.lastShown,
      visible: visible ?? this.visible,
      page: page ?? this.page,
      appCount: appCount ?? this.appCount,
      fileCount: fileCount ?? this.fileCount,
      filesScanning: filesScanning ?? this.filesScanning,
      note: identical(note, _keep) ? this.note : note as Note?,
      noteText: noteText ?? this.noteText,
      filling: identical(filling, _keep)
          ? this.filling
          : filling as SnippetFill?,
    );
  }
}

/// Runs one piece of work at a time. Asked for it again meanwhile, it
/// runs once more when that is done, however often it was asked. A run
/// that fails is passed over: whatever asks next tries again.
class _OneAtATime {
  _OneAtATime(this._work);

  final Future<void> Function() _work;
  Future<void>? _running;
  bool _again = false;

  Future<void> call() {
    if (_running != null) {
      _again = true;
      return _running!;
    }
    return _running = _run();
  }

  Future<void> _run() async {
    try {
      do {
        _again = false;
        try {
          await _work();
        } on Exception {
          // Passed over.
        }
      } while (_again);
    } finally {
      _running = null;
    }
  }
}

/// The folder settings are kept in step through, and what is wrong
/// with it.
typedef SyncStatus = ({String? folder, String? problem});

/// How bringing in a settings file went.
typedef ImportedSettings = ({bool hotkeyHeld, int scriptsLeftOut});

final barControllerProvider = NotifierProvider<BarController, BarState>(
  BarController.new,
);

class BarController extends Notifier<BarState> {
  bool _dismissing = false;

  /// What was typed before something was opened, oldest first. Kept
  /// while Watson runs, never written down.
  final _queries = <String>[];
  static const _queriesKept = 20;
  late final _appScan = _OneAtATime(_scanApps);
  late final _fileScan = _OneAtATime(_scanFiles);

  /// How long a look through folders that cannot be watched is
  /// trusted before the bar being opened starts another.
  static const _filesFresh = Duration(minutes: 5);

  /// How often everything is looked through anyway, bar open or not,
  /// for what watching missed.
  static const _lookAgain = Duration(minutes: 30);
  DateTime? _filesScanned;
  DateTime? _appsScanned;
  Timer? _lookTimer;

  /// How often the folder settings are kept in step through is looked
  /// at, bar open or not. Only its file's time is read unless it
  /// changed.
  static const _syncEvery = Duration(seconds: 30);
  Timer? _syncTimer;

  /// The folders files were last looked for in.
  List<String> _fileRoots = const [];
  bool _filesRecalled = false;

  /// What came and went while a look through the folders was under
  /// way, and whether there was too much of it to take in piece by
  /// piece.
  List<FolderEvent> _missed = [];
  bool _filesStale = false;

  /// While the window is up, a frame is asked for this often and given
  /// this long to reach the screen. Two lost in a row mean drawing has
  /// stopped; one may be the computer waking.
  static const _drawEvery = Duration(seconds: 5);
  static const _drawPatience = Duration(seconds: 4);
  bool _watchingDrawing = false;
  Timer? _drawTimer;

  late FolderWatch _appFolders;
  late FolderWatch _fileFolders;

  /// A note being written is kept this long after the last key, and
  /// its folder read again this long after the last time.
  static const _noteIdle = Duration(seconds: 2);
  static const _notesFresh = Duration(minutes: 1);
  Timer? _noteTimer;
  DateTime? _notesRead;
  Future<void> _iconsLoaded = Future.value();

  @override
  BarState build() {
    final subscription = ref.watch(barWindowProvider).events.listen(_onEvent);
    ref.onDispose(subscription.cancel);
    ref.onDispose(() => _noteTimer?.cancel());
    final watch = ref.watch(watchFolderProvider);
    final apps = _appFolders = FolderWatch(
      watch,
      // Linux tells only of a folder itself, where its apps mostly are.
      recursive: !Platform.isLinux,
      // What an app does inside its own bundle is not a new app.
      wanted: (event) => !event.path.contains('.app/'),
      onEvents: (_) => unawaited(scanApps()),
    );
    final files = _fileFolders = FolderWatch(
      watch,
      recursive: true,
      wanted: (event) => depthUnder(event.path, _fileRoots) != null,
      onEvents: _filesChanged,
    );
    ref.onDispose(() {
      _lookTimer?.cancel();
      _syncTimer?.cancel();
      _drawTimer?.cancel();
      apps.stop();
      files.stop();
    });
    ref.listen(
      settingsProvider.select((s) => s.notesFolder),
      (_, _) => _readNotes(),
    );
    ref.listen(settingsProvider, (before, settings) {
      _watchClipboard(settings);
      // Turned off, what was kept goes too: it is not left on disk for
      // a setting that says nothing is kept.
      if (before != null &&
          before.clipboardHistory &&
          !settings.clipboardHistory) {
        ref.read(clipboardHistoryProvider).clear();
      }
    });
    // A key read, or gone, changes what typing the keyword offers.
    ref.listen(askKeyProvider, (_, _) {
      // Once the engine has been told of it too.
      scheduleMicrotask(() {
        if (ref.mounted && state.page == BarPage.search) {
          _searchAgain(state.query);
        }
      });
    });
    ref.listen(settingsProvider.select((s) => s.files), (_, _) => scanFiles());
    ref.listen(settingsProvider.select((s) => s.openWindows), (_, find) {
      if (!find) ref.read(windowsSourceProvider).forget();
    });
    ref.listen(
      settingsProvider.select((s) => s.fileFolders),
      (_, _) => scanFiles(),
    );
    return BarState(hotkey: ref.read(settingsProvider).hotkey);
  }

  /// Claims the hotkey and fills the sources. Call once, at launch.
  /// With [show] the bar comes up without the hotkey, as it does for a
  /// copy started in place of one whose window had stopped.
  Future<void> start({bool show = false}) async {
    unawaited(_watchClipboard(ref.read(settingsProvider)));
    final registered = await ref
        .read(barWindowProvider)
        .setHotkey(state.hotkey);
    state = state.copyWith(hotkeyTaken: !registered);
    // After the hotkey: a folder in the cloud can be slow to read.
    await syncSettings();
    _syncTimer = Timer.periodic(_syncEvery, (_) => unawaited(syncSettings()));
    // After the sync, so a time changed on another computer counts.
    unawaited(ref.read(sceneStarterProvider).begin());
    ref.read(snippetTyperProvider);
    if (!ref.read(settingsProvider).welcomed) {
      unawaited(_welcome());
    } else if (show) {
      unawaited(ref.read(barWindowProvider).show());
    }

    final clock = Stopwatch()..start();
    try {
      await ref.read(searchEngineProvider).refresh();
    } on Exception {
      // The rest still starts, and the next look for apps tries again.
    }
    if (!ref.mounted) return;
    ref.read(timingsProvider).ms('indexed', clock.elapsedMicroseconds / 1000);
    _appsScanned = ref.read(nowProvider)();
    _appFolders.watch(ref.read(appCatalogProvider).folders);
    state = state.copyWith(
      indexing: false,
      appCount: ref.read(appsSourceProvider).count,
    );
    _search(state.query);
    _loadIcons();
    _lookTimer = Timer.periodic(_lookAgain, (_) => unawaited(reindex()));
    // Browsers too, unless the bar coming up already began a read.
    await Future.wait([
      scanFiles(),
      _readNotes(),
      if (!ref.read(browsersSourceProvider).readAsAsked) readBrowsers(),
    ]);
    unawaited(ref.read(updateProvider.notifier).lookIfDue());
  }

  /// Fetches the newer Watson that was found and hands over to its
  /// installer, which opens Watson again when it is done.
  Future<void> installUpdate() async {
    if (await ref.read(updateProvider.notifier).install()) await quit();
  }

  /// Reads the notes folder, which may have changed or been edited by
  /// another app.
  Future<void> _readNotes() async {
    _notesRead = ref.read(nowProvider)();
    final folder = notesFolderOf(
      ref.read(settingsProvider),
      ref.read(dataFolderProvider),
    );
    await ref.read(noteStoreProvider).open(Directory(folder));
  }

  /// Shows the note page on [action]'s note, or on a new one.
  void openNote(EditNote action) {
    _leaveNote();
    final note = action.note;
    state = state.copyWith(
      page: BarPage.note,
      note: note,
      noteText: note == null
          ? action.text
          : ref.read(noteStoreProvider).read(note),
    );
  }

  /// The note page's text is now [text]. It is kept once typing stops.
  void noteChanged(String text) {
    state = state.copyWith(noteText: text);
    _noteTimer?.cancel();
    _noteTimer = Timer(_noteIdle, _saveNote);
  }

  /// Keeps the note and goes back to the search field.
  void closeNote() {
    _leaveNote();
    state = state.copyWith(page: BarPage.search);
    _search(state.query);
  }

  /// Removes the note on the note page and goes back to search.
  void deleteNote() {
    _noteTimer?.cancel();
    final note = state.note;
    if (note != null) ref.read(noteStoreProvider).delete(note);
    state = state.copyWith(page: BarPage.search, note: null, noteText: '');
    _search(state.query);
  }

  /// Writes the note page's text to its file. Emptied, a note is only
  /// removed when [leaving]: the user may be about to type it afresh.
  void _saveNote({bool leaving = false}) {
    _noteTimer?.cancel();
    if (state.page != BarPage.note) return;
    if (!leaving && state.noteText.trim().isEmpty) return;
    final saved = ref.read(noteStoreProvider).save(state.note, state.noteText);
    state = state.copyWith(note: saved);
  }

  void _leaveNote() {
    if (state.page != BarPage.note) return;
    _saveNote(leaving: true);
    state = state.copyWith(note: null, noteText: '');
  }

  /// Checks, for as long as the window is up, that what is drawn still
  /// reaches the screen, and starts Watson afresh when it does not: a
  /// graphics driver that stops answering leaves the window frozen.
  Future<void> _watchDrawing() async {
    final drawn = ref.read(frameProbeProvider);
    if (drawn == null || _watchingDrawing) return;
    _watchingDrawing = true;
    var lost = 0;
    try {
      // A bar put away is still up until its hide is done, and that
      // waits for a frame: with drawing stopped it would stay for good.
      bool up() => ref.mounted && (state.visible || _dismissing);
      while (up()) {
        final reached = await drawn(_drawPatience);
        if (!up()) return;
        ref.read(timingsProvider).ms('frame', 0, reached ? 'drawn' : 'lost');
        if (reached) {
          lost = 0;
          final waited = Completer<void>();
          _drawTimer = Timer(_drawEvery, waited.complete);
          await waited.future;
        } else if (++lost == 2) {
          _saveNote();
          ref.read(timingsProvider).ms('restart', 0, 'drawing stopped');
          await ref.read(barWindowProvider).restart(show: state.visible);
          return;
        }
      }
    } finally {
      _watchingDrawing = false;
    }
  }

  /// Looks for apps and through the chosen folders again.
  Future<void> reindex() => Future.wait([
    scanApps(),
    if (ref.read(settingsProvider).files) scanFiles(),
  ]);

  /// Looks again for the apps that are installed. Asked while a look
  /// is under way, it looks once more when that one is done.
  Future<void> scanApps() => _appScan();

  Future<void> _scanApps() async {
    if (!ref.mounted) return;
    final source = ref.read(appsSourceProvider);
    _appsScanned = ref.read(nowProvider)();
    final clock = Stopwatch()..start();
    await source.refresh();
    if (!ref.mounted) return;
    ref
        .read(timingsProvider)
        .ms('apps', clock.elapsedMicroseconds / 1000, 'count=${source.count}');
    if (!_appFolders.whole) {
      _appFolders.watch(ref.read(appCatalogProvider).folders);
    }
    state = state.copyWith(appCount: source.count);
    _showChange();
    _loadUnseen(source.iconPaths);
  }

  /// Looks through the chosen folders again, or forgets them when files
  /// are turned off. Asked while a look is under way, it looks once
  /// more when that one is done, with the settings as they are then.
  Future<void> scanFiles() => _fileScan();

  Future<void> _scanFiles() async {
    if (!ref.mounted) return;
    final source = ref.read(filesSourceProvider);
    final settings = ref.read(settingsProvider);
    final wanted = settings.files;
    // Read from the settings themselves: told of a change, this runs
    // before a provider made from them has caught up.
    final folders = settings.fileFolders ?? ref.read(userFoldersProvider).usual;
    _filesScanned = ref.read(nowProvider)();
    _filesStale = false;
    _fileRoots = wanted ? folders : const [];
    // Watched from before the look, so nothing falls between the two.
    _fileFolders.watch(_fileRoots);
    state = state.copyWith(filesScanning: wanted);
    if (!_filesRecalled) {
      _filesRecalled = true;
      await source.recall(_fileRoots);
      if (!ref.mounted) return;
      if (source.count > 0) {
        state = state.copyWith(fileCount: source.count);
        _loadUnseen(source.iconPaths);
      }
    }
    final clock = Stopwatch()..start();
    try {
      await source.scan(_fileRoots);
    } on Exception {
      // Not left saying it is still looking; the next look tries again.
      if (ref.mounted) state = state.copyWith(filesScanning: false);
      _filesStale = true;
      rethrow;
    }
    if (!ref.mounted) return;
    ref
        .read(timingsProvider)
        .ms('files', clock.elapsedMicroseconds / 1000, 'count=${source.count}');
    state = state.copyWith(fileCount: source.count, filesScanning: false);
    // A search under way when the list was replaced gives up its look.
    _showChange();
    _loadUnseen(source.iconPaths);
    final missed = _missed;
    _missed = [];
    if (missed.isNotEmpty) _filesChanged(missed);
  }

  /// Takes in what came and went in the watched folders.
  void _filesChanged(List<FolderEvent> events) {
    if (!ref.read(settingsProvider).files) return;
    if (state.filesScanning) {
      // The look under way may already have passed where these were.
      _missed.addAll(events);
      if (_missed.length > FolderWatch.most) {
        _missed = [];
        _filesStale = true;
      }
      return;
    }
    if (events.length > FolderWatch.most) {
      // Too much to follow: an unzip, or a build. One look takes it all
      // in, but not one after another while it goes on.
      final scanned = _filesScanned;
      final recent =
          scanned != null &&
          ref.read(nowProvider)().difference(scanned) < _filesFresh;
      if (recent) {
        _filesStale = true;
      } else {
        unawaited(scanFiles());
      }
      return;
    }
    unawaited(() async {
      final source = ref.read(filesSourceProvider);
      final clock = Stopwatch()..start();
      await source.change(events, _fileRoots);
      if (!ref.mounted) return;
      ref
          .read(timingsProvider)
          .ms(
            'files-changed',
            clock.elapsedMicroseconds / 1000,
            'count=${source.count} events=${events.length}',
          );
      state = state.copyWith(fileCount: source.count);
      _showChange();
      _loadUnseen(source.iconPaths);
    }());
  }

  /// Puts what was just found into the list on screen, unless the user
  /// has already moved down it.
  void _showChange() {
    if (state.visible && state.page == BarPage.search && state.selected <= 0) {
      _search(state.query, keep: state.selected);
    }
  }

  /// Reads the icons among [paths] that no row has shown yet.
  void _loadUnseen(Iterable<String> paths) {
    final known = ref.read(iconsProvider);
    final unseen = [
      for (final path in paths)
        if (!known.containsKey(path)) path,
    ];
    if (unseen.isNotEmpty) _loadIcons(only: unseen);
  }

  /// When the browsers' files were last read: at launch, then as the
  /// bar comes up once [_browsersFresh] has passed. A file that has
  /// not changed is not read again, so this can be short.
  DateTime? _browsersRead;
  static const _browsersFresh = Duration(minutes: 1);

  /// Reads the bookmarks and history that changed since they were
  /// last read.
  Future<void> readBrowsers() async {
    _browsersRead = ref.read(nowProvider)();
    final source = ref.read(browsersSourceProvider);
    final clock = Stopwatch()..start();
    await source.read();
    if (!ref.mounted) return;
    ref
        .read(timingsProvider)
        .ms(
          'browsers',
          clock.elapsedMicroseconds / 1000,
          'bookmarks=${source.bookmarkCount} history=${source.historyCount}',
        );
    _showChange();
  }

  /// Asks what is open now. Run as the bar comes up, so the answer is
  /// there by the time anything is typed.
  Future<void> _lookAtWindows() async {
    final settings = ref.read(settingsProvider);
    if (!settings.openWindows) return;
    final source = ref.read(windowsSourceProvider);
    final runs = ref.read(sceneRunsProvider);
    final mark = runs.mark;
    final listed = await source.look(tabs: settings.browserTabs);
    if (!ref.mounted) return;
    if (listed) runs.forgetGone(source.known, mark: mark);
    // Typed before the answer came: show it, unless the user has
    // already moved down the list.
    if (state.query.trim().isNotEmpty && state.selected <= 0) {
      _search(state.query, keep: state.selected);
    }
    _loadUnseen(source.iconPaths);
  }

  /// Asks where sound can be played now, and shows the answer if it
  /// came after something was typed.
  Future<void> _lookAtOutputs() async {
    await ref.read(soundOutputsProvider).look();
    if (!ref.mounted) return;
    if (state.query.trim().isNotEmpty && state.selected <= 0) {
      _search(state.query, keep: state.selected);
    }
  }

  /// One load after another: each saves the icons it was asked for, and
  /// two at once would save over each other.
  ///
  /// With [only], those are read and kept beside the rest; without,
  /// every icon a row can show is read afresh.
  void _loadIcons({List<String>? only}) {
    final paths =
        only ??
        [
          ...ref.read(appsSourceProvider).iconPaths,
          ...ref.read(filesSourceProvider).iconPaths,
          ...ref.read(windowsSourceProvider).iconPaths,
        ];
    _iconsLoaded = _iconsLoaded.then((_) async {
      if (!ref.mounted) return;
      try {
        await ref
            .read(iconsProvider.notifier)
            .load(paths, adding: only != null);
      } on Exception {
        // These rows keep the icons they had; the next load is its own.
      }
    });
  }

  void setQuery(String query) => _search(query);

  void _keepQuery(String query) {
    if (query.trim().isEmpty) return;
    _queries
      ..remove(query)
      ..add(query);
    if (_queries.length > _queriesKept) _queries.removeAt(0);
  }

  /// Puts back the query typed before the last thing opened, when
  /// nothing is typed; or, showing one put back, the one before it.
  /// False when Up has nothing to put back, and moves the highlight.
  bool recallEarlier() {
    // What was searched for is not a value for a field.
    if (state.filling != null) return false;
    final from = state.query.isEmpty
        ? _queries.length
        : _queries.lastIndexOf(state.query);
    if (from < 0) return false;
    // The oldest stays where it is.
    if (from == 0) return _queries.isNotEmpty;
    _search(_queries[from - 1]);
    return true;
  }

  /// Puts what the selected row completes to in the bar: a keyword, or
  /// a folder to look inside.
  void complete() {
    final result = state.selectedResult;
    final text =
        result?.completion ??
        switch (result?.action) {
          ShowQuery(:final query) => query,
          _ => null,
        };
    if (text != null && text != state.query) _search(text);
  }

  /// Goes up from a path in the bar: takes off what was typed after its
  /// last folder, or that folder when nothing was. Any other query is
  /// left as it is.
  void goUp() {
    if (state.filling != null) return;
    final query = state.query;
    final keyword = ref.read(settingsProvider).keywords[Keyword.files];
    if (!query.toLowerCase().startsWith('$keyword ')) return;
    final separator = Platform.pathSeparator;
    final end = query.endsWith(separator) ? query.length - 1 : query.length;
    final cut = query.lastIndexOf(separator, end - 1);
    if (cut > keyword.length) _search(query.substring(0, cut + 1));
  }

  /// Moves the highlight by [delta] rows. With [wrap], stepping past
  /// either end comes round to the other; otherwise it stops there.
  void move(int delta, {bool wrap = false}) {
    final count = state.results.length;
    if (count == 0) return;
    // With none highlighted, down goes to the first row, up to the
    // last (with [wrap]) or the first.
    final from = state.selected < 0 && delta < 0 ? 0 : state.selected;
    final next = wrap
        ? (from + delta) % count
        : (from + delta).clamp(0, count - 1);
    state = state.copyWith(selected: next);
  }

  void select(int index) {
    if (index < 0 || index >= state.results.length) return;
    state = state.copyWith(selected: index);
  }

  /// Runs the highlighted result's own action, or [action] from its
  /// action list.
  Future<void> openSelected([ResultAction? action]) async {
    final result = state.selectedResult;
    if (result == null) return;
    return run(result, action ?? result.action);
  }

  /// Runs [action], one of [result]'s, and closes the bar unless the
  /// action is one that keeps it open.
  Future<void> run(SearchResult result, ResultAction action) async {
    if (action is NoAction) return;
    // What is typed for a field may be private: it is neither kept to
    // put back nor counted.
    if (action is FillField) return _fill();
    // Moving a file to the bin, or closing a scene, is not using it.
    if (result.remembered &&
        action is! Forget &&
        action is! TrashPath &&
        action is! CloseScene) {
      ref.read(usageStoreProvider).record(result.id, typed: state.query);
    }
    if (action is! ShowQuery &&
        action is! Forget &&
        action is! PinCopy &&
        action is! MarkCopy) {
      _keepQuery(state.query);
    }
    if (result.kind == ResultKind.calculator && action is CopyText) {
      // A number, in any form the calculator copies; a date or a time
      // is not one.
      final number = parseNumber(action.text) ?? double.tryParse(action.text);
      if (number != null) ref.read(lastAnswerProvider).value = number;
    }
    switch (action) {
      case NoAction() || FillField():
        return;
      case PasteSnippet(:final template, inputs: Map(isEmpty: true))
          when snippetInputs(template).isNotEmpty:
        state = state.copyWith(
          filling: SnippetFill(
            snippet: result.title,
            id: result.id,
            template: template,
            fields: snippetInputs(template),
            cameFrom: state.query,
          ),
        );
        return _search('');
      case ShowQuery(:final query):
        return _search(query);
      case RunScript():
        return _enterScript(action);
      case AskAi(:final words):
        return _ask(words);
      case CloseScene(:final scene):
        return _closeScene(scene);
      case PinCopy(:final entry):
        final pinned = ref.read(clipboardHistoryProvider).togglePin(entry);
        final was = state.selected;
        _search(state.query);
        // The bar stays open, and the highlight follows the entry, or
        // stays in its place if unpinning deleted it.
        final at = state.results.indexWhere(
          (row) =>
              row.more.any((more) => more is PinCopy && more.entry == pinned),
        );
        return select(at >= 0 ? at : was.clamp(0, state.results.length - 1));
      case MarkCopy(:final entry):
        ref.read(clipboardMarksProvider).toggle(entry);
        final at = state.selected;
        _search(state.query);
        return select(at);
      case Forget():
        switch (action) {
          case ForgetCopy(:final entry):
            ref.read(clipboardHistoryProvider).remove(entry);
            ref.read(clipboardMarksProvider).unmark(entry);
          case ForgetNote(:final note):
            ref.read(noteStoreProvider).delete(note);
        }
        final at = state.selected;
        _search(state.query);
        // Whatever row is now in its place.
        return select(at.clamp(0, state.results.length - 1));
      case EditNote():
        _search('');
        return openNote(action);
      case RunCommand(command: BarCommand.settings):
        _search('');
        return openSettings();
      case RunCommand(command: BarCommand.askSettings):
        _search('');
        return openSettings(at: 'ask');
      // Before the bar goes: only the app with the keyboard may hand it
      // to a window of its choosing.
      case FocusWindow(:final id):
        await ref.read(windowSwitcherProvider).focus(id);
        return dismiss();
      case FocusTab(:final tab):
        await ref.read(windowSwitcherProvider).focusTab(tab);
        return dismiss();
      case RunCommand(command: BarCommand.quit):
        await dismiss();
        return quit();
      case RunCommand(command: BarCommand.update):
        await dismiss();
        return installUpdate();
      case RunCommand(command: BarCommand.reindex):
        await dismiss();
        return reindex();
      case OutwardAction():
        await dismiss();
        return ref.read(actionRunnerProvider).run(action);
    }
  }

  /// Takes what is typed for the field being asked for, then asks the
  /// next one, or pastes once every field has a value.
  Future<void> _fill() async {
    final filling = state.filling;
    if (filling == null) return;
    final filled = filling.filled(state.query);
    if (filled.values.length < filled.fields.length) {
      state = state.copyWith(filling: filled);
      return _search('');
    }
    await dismiss();
    return ref
        .read(actionRunnerProvider)
        .run(PasteSnippet(filled.template, inputs: filled.inputs));
  }

  /// Escape while a snippet's fields are being asked for: nothing is
  /// pasted, what was typed for them is forgotten, and the bar goes
  /// back to the words that found the snippet, with the snippet
  /// highlighted. False when no snippet was being filled in.
  bool stopFilling() {
    final filling = state.filling;
    if (filling == null) return false;
    state = state.copyWith(filling: null);
    _search(filling.cameFrom);
    select(state.results.indexWhere((row) => row.id == filling.id));
    return true;
  }

  /// Shows the welcome on a new installation, once: it is recorded as
  /// shown before it is read, so closing it any way is enough.
  Future<void> _welcome() async {
    ref.read(settingsProvider.notifier).setWelcomed();
    state = state.copyWith(page: BarPage.welcome);
    await ref.read(barWindowProvider).show();
  }

  /// The welcome again, asked for in Settings.
  void openWelcome() => state = state.copyWith(page: BarPage.welcome);

  void closeWelcome() {
    state = state.copyWith(page: BarPage.search);
    _search(state.query);
  }

  /// [at] names the section to open at; see `SettingsSection`.
  void openSettings({String? at}) {
    ref.read(settingsOpenAtProvider).section = at;
    _leaveNote();
    state = state.copyWith(page: BarPage.settings);
  }

  /// Back to the search field, with results that follow any change
  /// just made.
  void closeSettings() {
    state = state.copyWith(page: BarPage.search);
    _search(state.query);
  }

  /// Makes [hotkey] the one that opens the bar, and remembers it. False,
  /// with the old hotkey back in place, when another app holds it.
  Future<bool> changeHotkey(Hotkey hotkey) async {
    final window = ref.read(barWindowProvider);
    if (!await window.setHotkey(hotkey)) {
      await resumeHotkey();
      return false;
    }
    ref.read(settingsProvider.notifier).setHotkey(hotkey);
    state = state.copyWith(hotkey: hotkey, hotkeyTaken: false);
    return true;
  }

  /// Writes the settings to a file in [folder] and answers its path.
  /// A file already there is left alone and another name is used.
  String exportSettings(String folder) => _writeNew(
    folder,
    SettingsFile.name,
    SettingsFile.write(ref.read(settingsProvider)),
  );

  /// Writes [Diagnostics] to a file in [folder] and answers its path,
  /// named as [exportSettings] names its file.
  String exportDiagnostics(String folder) {
    final update = ref.read(updateProvider);
    final finder = ref.read(fileFinderProvider);
    final settings = ref.read(settingsProvider);
    return _writeNew(
      folder,
      Diagnostics.name,
      Diagnostics.write(
        version: watsonVersion,
        os: Platform.operatingSystem,
        osVersion: Platform.operatingSystemVersion,
        locale: Platform.localeName,
        settings: settings,
        problems: {
          'settingsSetAside': ?ref.read(settingsStoreProvider).setAside,
          'clipboardSetAside': ?ref.read(clipboardHistoryProvider).setAside,
          'usageSetAside': ?ref.read(usageStoreProvider).setAside,
          if (update is UpdateFailed) 'updateFailed': update.message,
          if (state.hotkeyTaken) 'hotkeyTaken': state.hotkey.label,
        },
        fileFinder: !settings.files || finder == null
            ? null
            : ref.read(filesSourceProvider).finding
            ? '${finder.name} is answering'
            : finder.ready
            ? '${finder.name} is not answering'
            : '${finder.name} is not running',
      ),
    );
  }

  /// Writes [text] to [name] in [folder], or, when that is taken, to
  /// the first free `name (2)`, `name (3)`…, and answers the path.
  String _writeNew(String folder, String name, String text) {
    final dot = name.lastIndexOf('.');
    final stem = name.substring(0, dot);
    final ext = name.substring(dot);
    var file = File('$folder${Platform.pathSeparator}$name');
    for (var n = 2; file.existsSync(); n++) {
      file = File('$folder${Platform.pathSeparator}$stem ($n)$ext');
    }
    file.writeAsStringSync(text);
    return file.path;
  }

  /// Takes on the settings in the file at [path]. Throws a
  /// [FormatException] or a [FileSystemException] when it cannot be
  /// read as one. [ImportedSettings.hotkeyHeld] is false when
  /// everything was taken but the hotkey, which another app holds
  /// here; scripts are never taken, and are counted instead.
  Future<ImportedSettings> importSettings(String path) async {
    final current = ref.read(settingsProvider);
    final text = File(path).readAsStringSync();
    final read = SettingsFile.read(
      text,
      current: current,
      folderExists: (folder) => Directory(folder).existsSync(),
      onMac: Platform.isMacOS,
    );
    final scripts = SettingsFile.scriptsIn(text, current: current).length;
    ref
        .read(settingsProvider.notifier)
        .replace(read.copyWith(hotkey: current.hotkey));
    final held =
        read.hotkey == current.hotkey || await changeHotkey(read.hotkey);
    _search(state.query);
    return (hotkeyHeld: held, scriptsLeftOut: scripts);
  }

  /// Keeps the settings in step with [folder] from now on. With
  /// [theirs] the folder's settings are taken, those here kept first as
  /// [SettingsSync.beforeSync]; otherwise those here are written there.
  Future<void> linkSettings(String folder, {required bool theirs}) async {
    final sync = ref.read(settingsSyncProvider);
    final current = ref.read(settingsProvider);
    sync.link(folder, current, theirs: theirs);
    await syncSettings();
    sync.push(ref.read(settingsProvider));
    _syncProblem();
  }

  /// Stops keeping the settings in step; the folder's file stays.
  void unlinkSettings() {
    ref.read(settingsSyncProvider).unlink();
    _syncProblem();
  }

  /// Puts what [SettingsSync] knows where Settings shows it.
  void _syncProblem() {
    final sync = ref.read(settingsSyncProvider);
    final status = (folder: sync.folder, problem: sync.problem);
    if (status != state.sync) state = state.copyWith(sync: status);
  }

  /// Takes what was changed in the folder settings are kept in step
  /// through since it was last looked at, and writes there what could
  /// not be written before.
  Future<void> syncSettings() async {
    final sync = ref.read(settingsSyncProvider);
    if (sync.folder == null) return;
    final current = ref.read(settingsProvider);
    final taken = sync.pull(
      current,
      folderExists: (folder) => Directory(folder).existsSync(),
      onMac: Platform.isMacOS,
    );
    if (taken != null) {
      var settled = taken;
      if (taken.hotkey != current.hotkey) {
        if (await ref.read(barWindowProvider).setHotkey(taken.hotkey)) {
          state = state.copyWith(hotkey: taken.hotkey, hotkeyTaken: false);
        } else {
          // Held by another app here: this computer keeps its own, and
          // the folder keeps the other.
          settled = taken.copyWith(hotkey: current.hotkey);
          await resumeHotkey();
        }
        if (!ref.mounted) return;
      }
      // Anything changed here while the hotkey was claimed stays.
      final now = ref.read(settingsProvider);
      settled = SettingsSync.over(current, settled, now);
      ref.read(settingsProvider.notifier).take(settled);
      sync.settled(now, settled);
      _searchAgain(state.query);
    }
    if (sync.behind) sync.push(ref.read(settingsProvider));
    _syncProblem();
  }

  /// Lets go of the hotkey, so pressing it can be read as a new choice.
  Future<void> suspendHotkey() => ref.read(barWindowProvider).setHotkey(null);

  Future<void> resumeHotkey() async {
    final registered = await ref
        .read(barWindowProvider)
        .setHotkey(state.hotkey);
    state = state.copyWith(hotkeyTaken: !registered);
  }

  /// Clears the bar and hides it.
  Future<void> dismiss() async {
    // Opening an app also takes focus away, which would dismiss twice.
    if (_dismissing) return;
    _dismissing = true;
    try {
      _leaveNote();
      ref.read(clipboardMarksProvider).clear();
      state = state.copyWith(
        visible: false,
        page: BarPage.search,
        filling: null,
      );
      _search('');
      await ref.read(barWindowProvider).hide();
    } finally {
      _dismissing = false;
    }
  }

  Future<void> quit() => ref.read(barWindowProvider).quit();

  /// Whether a copy made in [app], whose identifier is [appId], goes in
  /// the history. Either may be listed: on a Mac not set to English the
  /// name is translated, and the identifier is not.
  bool _records(String app, String appId) {
    final settings = ref.read(settingsProvider);
    return settings.clipboardHistory &&
        !isUnrecorded(settings.unrecordedApps, app) &&
        !isUnrecorded(settings.unrecordedApps, appId);
  }

  void _onEvent(BarWindowEvent event) {
    switch (event) {
      case BarShown():
        state = state.copyWith(lastShown: event, visible: true);
        unawaited(syncSettings());
        unawaited(_lookAtWindows());
        unawaited(_lookAtOutputs());
        unawaited(_watchDrawing());
        unawaited(ref.read(updateProvider.notifier).lookIfDue());
        // A script's list may have changed since it was last asked.
        ref.read(scriptsSourceProvider).forget();
        final read = _notesRead;
        if (read != null &&
            state.page != BarPage.note &&
            ref.read(nowProvider)().difference(read) > _notesFresh) {
          unawaited(_readNotes());
        }
        // Folders that are watched are up to date already.
        final now = ref.read(nowProvider)();
        bool old(DateTime? looked) =>
            looked != null && now.difference(looked) > _filesFresh;
        if (ref.read(settingsProvider).files &&
            (_fileFolders.whole ? _filesStale : old(_filesScanned))) {
          unawaited(scanFiles());
        }
        if (!_appFolders.whole && old(_appsScanned)) unawaited(scanApps());
        // The engine gives the source what Settings now ask of it.
        ref.read(searchEngineProvider);
        final browsers = ref.read(browsersSourceProvider);
        final browsersRead = _browsersRead;
        if (!browsers.readAsAsked ||
            browsersRead != null &&
                now.difference(browsersRead) > _browsersFresh) {
          unawaited(readBrowsers());
        }
      case BarBlurred():
        // Settings and a note stay up while the user looks at another
        // window; the note is kept in case they never come back.
        if (state.page == BarPage.search) unawaited(dismiss());
        _saveNote();
      case BarHotkeyWhileOpen():
        unawaited(dismiss());
      case SettingsRequested():
        openSettings();
      case ClipboardCopied(:final text, :final app, :final appId):
        if (_records(app, appId)) {
          ref.read(clipboardHistoryProvider).addText(text);
        }
      case ClipboardImageCopied(
        :final png,
        :final width,
        :final height,
        :final app,
        :final appId,
      ):
        if (_records(app, appId) &&
            ref.read(settingsProvider).clipboardImages) {
          ref.read(clipboardHistoryProvider).addImage(png, width, height);
        }
      case ClipboardFilesCopied(:final paths, :final app, :final appId):
        if (_records(app, appId) && ref.read(settingsProvider).clipboardFiles) {
          ref.read(clipboardHistoryProvider).addFiles(paths);
        }
      case NotificationClicked(:final tag):
        unawaited(_showScene(tag));
      // Scenes that start by themselves listen for these.
      case ComputerSleeping() ||
          ComputerWoke() ||
          ScreenLocked() ||
          ScreenUnlocked() ||
          ScreensChanged() ||
          ScreensAsleep() ||
          ScreensAwake() ||
          ClockChanged():
        break;
    }
  }

  /// Opens the bar on the scene called [name], which started by itself,
  /// so closing it is a key away. Left as it is while it is open on
  /// something else.
  Future<void> _showScene(String name) async {
    final scenes = ref.read(settingsProvider).scenes;
    if (!scenes.any((scene) => scene.name == name)) return;
    if (state.visible) {
      if (state.page == BarPage.search) _search(name);
      return;
    }
    state = state.copyWith(page: BarPage.search, filling: null);
    _search(name);
    await ref.read(barWindowProvider).show();
  }

  /// Has the window report only the kinds of copy that are kept, so a
  /// large picture is not read just to be thrown away.
  Future<void> _watchClipboard(Settings settings) {
    final keep = settings.clipboardHistory;
    return ref
        .read(barWindowProvider)
        .setClipboardKinds(
          text: keep,
          images: keep && settings.clipboardImages,
          files: keep && settings.clipboardFiles,
        );
  }

  /// Has a long list of files looked through for the words typed, and
  /// shows what was found if the same words are still typed.
  Future<void> _findFiles() async {
    final source = ref.read(filesSourceProvider);
    if (!source.waiting) return;
    final query = state.query;
    if (!await source.answer() || !ref.mounted) return;
    // What the finder or recent files gave may be of kinds no look
    // through the chosen folders has shown.
    _loadUnseen(source.iconPaths);
    // The rows above the files stay where they are.
    _searchAgain(query);
  }

  /// Searches again for [query] if it is still what is typed, with the
  /// highlight left where it is if it has been moved, in the same change
  /// as the new rows, so nothing sees it go to the top and back. A row
  /// kept from words typed before is unrelated to what replaces it, so
  /// the highlight on one goes back to the top.
  void _searchAgain(String query) {
    if (state.query != query) return;
    final kept = state.selectedResult?.id.startsWith(keptRowPrefix) ?? false;
    _search(query, keep: kept ? null : state.selected);
  }

  /// Loads the icons of rows a script has just given.
  void _loadScriptIcons(ScriptsSource source) {
    if (source.newIconPaths() case final paths when paths.isNotEmpty) {
      _loadUnseen(paths);
    }
  }

  /// Runs the script the list is waiting for, and shows what it
  /// printed if the same words are still typed.
  Future<void> _runScript() async {
    final source = ref.read(scriptsSourceProvider);
    // Each search, as the rows a script gave or its icon in Settings
    // may name a file no row has shown; each is read once.
    _loadScriptIcons(source);
    if (!source.waiting) return source.stop();
    // True when what is typed now still wants this answer, though it
    // may not be letter for letter what was typed when it was asked.
    final answered = await source.answer(
      // Items printed a line at a time join the list below the rows
      // already there, which stay put under the highlight.
      onMore: () {
        if (ref.mounted) _searchAgain(state.query);
      },
    );
    if (!answered || !ref.mounted) return;
    // The rows it printed a line at a time stay put as it ends.
    _searchAgain(state.query);
  }

  /// Closes what a run of [scene] opened, then shows what that came to
  /// in one row, if the bar is still open on the same words: closing
  /// waits a moment, and the user may have typed on, or an app asking
  /// to save may have taken the bar away.
  Future<void> _closeScene(Scene scene) async {
    final wait = ref.read(sceneCloseWaitProvider);
    final typed = state.query;
    final shown = state.lastShown;
    final closing = await ref
        .read(sceneRunsProvider)
        .close(
          scene,
          ref.read(windowSwitcherProvider),
          readTabs: ref.read(settingsProvider).browserTabs,
          wait: () => Future<void>.delayed(wait),
        );
    if (!ref.mounted ||
        !state.visible ||
        state.page != BarPage.search ||
        state.query != typed ||
        !identical(state.lastShown, shown)) {
      return;
    }
    state = state.copyWith(
      sections: [
        ResultSection('Scene', [
          SearchResult(
            id: 'scene-closed:${scene.name.toLowerCase()}',
            title: closing.title,
            subtitle: closing.detail,
            kind: ResultKind.scene,
            action: const NoAction(),
            score: 0,
            remembered: false,
            exclusive: true,
          ),
        ]),
      ],
      selected: 0,
    );
  }

  /// Runs a script set to run on Enter, showing it running; then, if
  /// the same words are still typed, what it printed, or the bar closes
  /// when it printed nothing and nothing else is open in it.
  Future<void> _enterScript(RunScript action) async {
    final source = ref.read(scriptsSourceProvider);
    final ran = source.enter(
      action.keyword,
      action.words,
      // Called only while the run is shown, though the words may not be
      // letter for letter those typed when Enter was pressed.
      onMore: () {
        if (ref.mounted) _searchAgain(state.query);
      },
    );
    _search(state.query);
    final end = await ran;
    if (!ref.mounted) return;
    // The source knows whether what is typed now still wants this
    // answer, though it may not be letter for letter what was typed.
    if (end == EnterRun.replaced) return;
    if (end == EnterRun.done && state.visible && state.page == BarPage.search) {
      return dismiss();
    }
    // The search finds what the rows name, icons included; the rows it
    // printed a line at a time stay put as it ends.
    _searchAgain(state.query);
  }

  /// Sends [words] to the AI chosen in Settings, showing the answer as
  /// it comes while the same words stay typed. Not waited for: the bar
  /// stays free while the answer is written.
  void _ask(String words) {
    final asked = ref
        .read(askSourceProvider)
        .enter(
          words,
          onMore: () {
            if (ref.mounted) _searchAgain(state.query);
          },
        );
    _search(state.query);
    unawaited(asked);
  }

  /// Whether [sections] start with a symbol a plain word found: only
  /// `:` and a name may put one where Enter pastes it.
  static bool _symbolFirst(String query, List<ResultSection> sections) {
    final words = query.trimLeft();
    return words.isNotEmpty &&
        !words.startsWith(EmojiSource.mark) &&
        sections.firstOrNull?.results.firstOrNull?.kind == ResultKind.emoji;
  }

  /// Shows what [query] finds, with the highlight on the row at [keep]
  /// if there is one, else on the first, unless that is a symbol found
  /// by a word typed without `:`: then on none. A symbol highlighted
  /// is followed to where it is now; any other row whose place a
  /// symbol takes, after such a word, leaves none highlighted.
  void _search(String query, {int? keep}) {
    if (state.filling case final filling?) {
      state = state.copyWith(
        query: query,
        sections: [
          ResultSection('Snippet', [_fieldRow(filling)]),
        ],
        selected: 0,
      );
      return;
    }
    final sections = ref.read(searchEngineProvider).search(query);
    final count = sections.fold(
      0,
      (sum, section) => sum + section.results.length,
    );
    var at = keep != null && keep >= 0 && keep < count
        ? keep
        : _symbolFirst(query, sections)
        ? -1
        : 0;
    if (keep != null && at >= 0 && count > 0) {
      final rows = [for (final section in sections) ...section.results];
      final was = state.selectedResult;
      if (was?.kind == ResultKind.emoji) {
        // Files found later are listed above a symbol already chosen.
        final now = rows.indexWhere((row) => row.id == was!.id);
        if (now >= 0) at = now;
      } else if (rows[at].kind == ResultKind.emoji &&
          !query.trimLeft().startsWith(EmojiSource.mark)) {
        // The row highlighted is gone, and a symbol took its place.
        at = -1;
      }
    }
    state = state.copyWith(query: query, sections: sections, selected: at);
    unawaited(_runScript());
    unawaited(_findFiles());
    unawaited(_loadWanted());
  }

  /// The one row shown while [filling] asks for a field. Its title
  /// stays the same as the value is typed, so a screen reader says it
  /// once.
  static SearchResult _fieldRow(SnippetFill filling) {
    final count = filling.fields.length;
    return SearchResult(
      id: 'snippet-field:${filling.values.length}',
      title: filling.field,
      subtitle: [
        'Type a value for ${filling.snippet}',
        if (count > 1) '${filling.values.length + 1} of $count',
      ].join(' · '),
      kind: ResultKind.snippet,
      action: FillField(last: filling.last),
      score: 0,
      remembered: false,
      exclusive: true,
    );
  }

  /// Fetches exchange rates or reads time zones the query asked for, and
  /// answers it if the same words are still typed.
  ///
  /// Each on its own, so a time is not kept waiting on the network.
  Future<void> _loadWanted() async {
    final query = state.query;
    Future<void> answer(Future<bool> loading) async {
      if (!await loading) return;
      if (ref.mounted && state.query == query) _search(query);
    }

    await Future.wait([
      answer(ref.read(currencyRatesProvider).fetchIfWanted()),
      answer(ref.read(zoneDataProvider).loadIfWanted()),
    ]);
  }
}
