import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ask/asker.dart';
import '../clipboard/unrecorded_apps.dart';
import '../platform/platform.dart';
import '../search/keywords.dart';
import '../scenes/scene.dart';
import '../scenes/scene_start.dart';
import '../scripts/script_command.dart';
import '../snippets/snippet.dart';
import '../snippets/typed_snippets.dart';
import '../web/web_search.dart';
import 'kept_file.dart';
import 'custom_scheme.dart';
import 'providers.dart';

/// Which of the two looks to use.
enum ThemeChoice {
  system('System'),
  light('Light'),
  dark('Dark');

  const ThemeChoice(this.label);
  final String label;
}

/// What the user chose in Settings.
class Settings {
  const Settings({
    this.theme = ThemeChoice.system,
    this.hotkey = Hotkey.altSpace,
    this.rankByUse = true,
    this.checkForUpdates = true,
    this.currencyRates = true,
    this.scheme = 'watson',
    this.customSchemes = const [],
    this.webSearches = WebSearch.defaults,
    this.webOffer = true,
    this.clipboardHistory = true,
    this.clipboardImages = true,
    this.clipboardFiles = true,
    this.unrecordedApps = usualUnrecordedApps,
    this.snippets = const [],
    this.typedSnippets = false,
    this.snippetPrefix = defaultSnippetPrefix,
    this.scenes = const [],
    this.sceneStarts = const [],
    this.screenStarts = const [],
    this.sceneStartsOn = false,
    this.scripts = const [],
    this.files = true,
    this.fileFolders,
    this.openWindows = true,
    this.browserTabs = true,
    this.bookmarks = true,
    this.browserHistory = true,
    this.notesFolder,
    this.askAi = false,
    this.askService = AiService.anthropic,
    this.askModel,
    this.keywords = const Keywords(),
    this.welcomed = true,
  });

  final ThemeChoice theme;

  /// The id of the colour scheme; see `ui/schemes.dart`.
  final String scheme;

  /// Colour schemes of the user's own, in the order they were made.
  final List<CustomScheme> customSchemes;
  final Hotkey hotkey;

  /// Whether what is opened most rises in the list and fills "Recent".
  final bool rankByUse;

  /// Whether Watson looks for a newer release without being asked.
  final bool checkForUpdates;

  /// Whether a currency conversion may fetch the day's exchange rates.
  final bool currencyRates;

  /// The sites the bar can search, in the order Settings lists them.
  final List<WebSearch> webSearches;

  /// Whether the first of [webSearches] that takes words is offered for
  /// anything typed; see [WebSearch.offered].
  final bool webOffer;

  /// Whether what is copied is remembered for `cb`.
  final bool clipboardHistory;

  /// Whether that includes pictures, and files copied in the file
  /// manager. Neither matters while [clipboardHistory] is off.
  final bool clipboardImages;
  final bool clipboardFiles;

  /// Apps whose copies are never recorded; see `isUnrecorded`.
  final List<String> unrecordedApps;

  /// Text kept to paste again, in the order Settings lists it.
  final List<Snippet> snippets;

  /// Whether a snippet's keyword typed after [snippetPrefix] in any app
  /// is replaced by the snippet. Off until the user turns it on on this
  /// computer, as it watches the keyboard; see `TypedSnippets`.
  final bool typedSnippets;

  /// What is typed before a keyword for [typedSnippets], such as the
  /// `;` of `;sig`.
  final String snippetPrefix;

  /// Sets of things opened together, in the order Settings lists them.
  final List<Scene> scenes;

  /// When scenes start by themselves at a time; at most one for each
  /// scene.
  final List<SceneStart> sceneStarts;

  /// When scenes start by themselves as a screen connects; at most one
  /// for each scene. Kept with [sceneStarts] in the file, under one key,
  /// so the two sync together.
  final List<ScreenStart> screenStarts;

  /// Whether scenes may start by themselves on this computer. Off until
  /// the user turns it on here, whatever another computer says.
  final bool sceneStartsOn;

  /// Scripts of the user's own, each run by a keyword.
  final List<ScriptCommand> scripts;

  /// Whether files and folders are found by name.
  final bool files;

  /// The folders looked in. Null until the user changes them, which
  /// means the ones the OS gives everybody.
  final List<String>? fileFolders;

  /// Whether open windows are found by title, and browser tabs with
  /// them. The second does not matter while the first is off.
  final bool openWindows;
  final bool browserTabs;

  /// Whether browsers' bookmarks are found among apps and files, and
  /// their history listed under its keyword.
  final bool bookmarks;
  final bool browserHistory;

  /// Where notes are kept. Null is a folder of Watson's own, beside
  /// its other files.
  final String? notesFolder;

  /// Whether questions may be sent to [askService]. Off until the user
  /// turns it on; nothing is sent without their key either.
  final bool askAi;
  final AiService askService;

  /// The model asked; null is the service's own small one.
  final String? askModel;

  /// [askModel], or the service's own when there is none.
  String get askModelOrStandard => askModel ?? askService.standardModel;

  /// What is typed to open each of Watson's own lists.
  final Keywords keywords;

  /// Whether the welcome has been shown. False only on an installation
  /// with no settings yet; see [SettingsStore.read].
  final bool welcomed;

  static const _keep = Object();

  Settings copyWith({
    ThemeChoice? theme,
    Hotkey? hotkey,
    bool? rankByUse,
    bool? checkForUpdates,
    bool? currencyRates,
    String? scheme,
    List<CustomScheme>? customSchemes,
    List<WebSearch>? webSearches,
    bool? webOffer,
    bool? clipboardHistory,
    bool? clipboardImages,
    bool? clipboardFiles,
    List<String>? unrecordedApps,
    List<Snippet>? snippets,
    bool? typedSnippets,
    String? snippetPrefix,
    List<Scene>? scenes,
    List<SceneStart>? sceneStarts,
    List<ScreenStart>? screenStarts,
    bool? sceneStartsOn,
    List<ScriptCommand>? scripts,
    bool? files,
    Object? fileFolders = _keep,
    bool? openWindows,
    bool? browserTabs,
    bool? bookmarks,
    bool? browserHistory,
    Object? notesFolder = _keep,
    bool? askAi,
    AiService? askService,
    Object? askModel = _keep,
    Keywords? keywords,
    bool? welcomed,
  }) {
    return Settings(
      theme: theme ?? this.theme,
      hotkey: hotkey ?? this.hotkey,
      rankByUse: rankByUse ?? this.rankByUse,
      checkForUpdates: checkForUpdates ?? this.checkForUpdates,
      currencyRates: currencyRates ?? this.currencyRates,
      scheme: scheme ?? this.scheme,
      customSchemes: customSchemes ?? this.customSchemes,
      webSearches: webSearches ?? this.webSearches,
      webOffer: webOffer ?? this.webOffer,
      clipboardHistory: clipboardHistory ?? this.clipboardHistory,
      clipboardImages: clipboardImages ?? this.clipboardImages,
      clipboardFiles: clipboardFiles ?? this.clipboardFiles,
      unrecordedApps: unrecordedApps ?? this.unrecordedApps,
      snippets: snippets ?? this.snippets,
      typedSnippets: typedSnippets ?? this.typedSnippets,
      snippetPrefix: snippetPrefix ?? this.snippetPrefix,
      scenes: scenes ?? this.scenes,
      sceneStarts: sceneStarts ?? this.sceneStarts,
      screenStarts: screenStarts ?? this.screenStarts,
      sceneStartsOn: sceneStartsOn ?? this.sceneStartsOn,
      scripts: scripts ?? this.scripts,
      files: files ?? this.files,
      fileFolders: identical(fileFolders, _keep)
          ? this.fileFolders
          : fileFolders as List<String>?,
      openWindows: openWindows ?? this.openWindows,
      browserTabs: browserTabs ?? this.browserTabs,
      bookmarks: bookmarks ?? this.bookmarks,
      browserHistory: browserHistory ?? this.browserHistory,
      notesFolder: identical(notesFolder, _keep)
          ? this.notesFolder
          : notesFolder as String?,
      askAi: askAi ?? this.askAi,
      askService: askService ?? this.askService,
      askModel: identical(askModel, _keep)
          ? this.askModel
          : askModel as String?,
      keywords: keywords ?? this.keywords,
      welcomed: welcomed ?? this.welcomed,
    );
  }

  Map<String, Object> toJson() => {
    'theme': theme.name,
    'hotkey': hotkey.toJson(),
    'rankByUse': rankByUse,
    'checkForUpdates': checkForUpdates,
    'currencyRates': currencyRates,
    'scheme': scheme,
    'customSchemes': [for (final custom in customSchemes) custom.toJson()],
    'webSearches': [for (final search in webSearches) search.toJson()],
    'webOffer': webOffer,
    'clipboardHistory': clipboardHistory,
    'clipboardImages': clipboardImages,
    'clipboardFiles': clipboardFiles,
    // Only what differs from the usual list, so apps added to it in a
    // later version reach everyone who has not removed them.
    'unrecordedAdded': [
      for (final app in unrecordedApps)
        if (!isUnrecorded(usualUnrecordedApps, app)) app,
    ],
    'unrecordedRemoved': [
      for (final app in usualUnrecordedApps)
        if (!isUnrecorded(unrecordedApps, app)) app,
    ],
    'snippets': [for (final snippet in snippets) snippet.toJson()],
    'typedSnippets': typedSnippets,
    'snippetPrefix': snippetPrefix,
    'scenes': [for (final scene in scenes) scene.toJson()],
    'sceneStarts': [
      for (final start in sceneStarts) start.toJson(),
      for (final start in screenStarts) start.toJson(),
    ],
    'sceneStartsOn': sceneStartsOn,
    'scripts': [for (final script in scripts) script.toJson()],
    'files': files,
    'fileFolders': ?fileFolders,
    'openWindows': openWindows,
    'browserTabs': browserTabs,
    'bookmarks': bookmarks,
    'browserHistory': browserHistory,
    'notesFolder': ?notesFolder,
    'askAi': askAi,
    'askService': askService.name,
    // A key in the wrong field is never written anywhere.
    'askModel': ?(askModel != null && AiService.looksLikeKey(askModel!)
        ? null
        : askModel),
    'keywords': keywords.toJson(),
    'welcomed': welcomed,
  };

  /// Anything missing or not understood keeps its default, so a file
  /// from a newer or older version still loads.
  factory Settings.fromJson(Map<String, Object?> json) {
    const defaults = Settings();
    final rankByUse = json['rankByUse'];
    final checkForUpdates = json['checkForUpdates'];
    final currencyRates = json['currencyRates'];
    final scheme = json['scheme'];
    final customSchemes = json['customSchemes'];
    final webSearches = json['webSearches'];
    final webOffer = json['webOffer'];
    final clipboardHistory = json['clipboardHistory'];
    final clipboardImages = json['clipboardImages'];
    final clipboardFiles = json['clipboardFiles'];
    List<String> names(Object? list) =>
        list is List ? list.whereType<String>().toList() : const [];
    final removed = names(json['unrecordedRemoved']);
    final snippets = json['snippets'];
    final scenes = json['scenes'];
    final sceneStarts = json['sceneStarts'];
    final scripts = json['scripts'];
    final files = json['files'];
    final fileFolders = json['fileFolders'];
    final openWindows = json['openWindows'];
    final browserTabs = json['browserTabs'];
    final bookmarks = json['bookmarks'];
    final browserHistory = json['browserHistory'];
    final notesFolder = json['notesFolder'];
    final askModel = json['askModel'];
    final read = Settings(
      theme: ThemeChoice.values.asNameMap()[json['theme']] ?? defaults.theme,
      hotkey: Hotkey.fromJson(json['hotkey']) ?? defaults.hotkey,
      rankByUse: rankByUse is bool ? rankByUse : defaults.rankByUse,
      checkForUpdates: checkForUpdates is bool
          ? checkForUpdates
          : defaults.checkForUpdates,
      currencyRates: currencyRates is bool
          ? currencyRates
          : defaults.currencyRates,
      scheme: scheme is String ? scheme : defaults.scheme,
      customSchemes: customSchemes is List
          ? [for (final entry in customSchemes) ?CustomScheme.fromJson(entry)]
          : defaults.customSchemes,
      // An empty list is a choice; a missing one is an older file.
      webSearches: webSearches is List
          ? [for (final entry in webSearches) ?WebSearch.fromJson(entry)]
          : defaults.webSearches,
      webOffer: webOffer is bool ? webOffer : defaults.webOffer,
      clipboardHistory: clipboardHistory is bool
          ? clipboardHistory
          : defaults.clipboardHistory,
      clipboardImages: clipboardImages is bool
          ? clipboardImages
          : defaults.clipboardImages,
      clipboardFiles: clipboardFiles is bool
          ? clipboardFiles
          : defaults.clipboardFiles,
      unrecordedApps: distinctApps([
        for (final app in usualUnrecordedApps)
          if (!isUnrecorded(removed, app)) app,
        ...names(json['unrecordedAdded']),
      ]),
      snippets: snippets is List
          ? [for (final entry in snippets) ?Snippet.fromJson(entry)]
          : defaults.snippets,
      scenes: scenes is List
          ? [for (final entry in scenes) ?Scene.fromJson(entry)]
          : defaults.scenes,
      sceneStarts: sceneStarts is List
          ? _oneEach([
              for (final entry in sceneStarts) ?SceneStart.fromJson(entry),
            ], (start) => start.scene)
          : defaults.sceneStarts,
      screenStarts: sceneStarts is List
          ? _oneEach([
              for (final entry in sceneStarts) ?ScreenStart.fromJson(entry),
            ], (start) => start.scene)
          : defaults.screenStarts,
      sceneStartsOn: json['sceneStartsOn'] == true,
      typedSnippets: json['typedSnippets'] == true,
      snippetPrefix: switch (json['snippetPrefix']) {
        final String prefix when snippetPrefixProblem(prefix) == null => prefix,
        _ => defaults.snippetPrefix,
      },
      scripts: scripts is List
          ? [for (final entry in scripts) ?ScriptCommand.fromJson(entry)]
          : defaults.scripts,
      files: files is bool ? files : defaults.files,
      fileFolders: fileFolders is List
          ? fileFolders.whereType<String>().toList()
          : null,
      openWindows: openWindows is bool ? openWindows : defaults.openWindows,
      browserTabs: browserTabs is bool ? browserTabs : defaults.browserTabs,
      bookmarks: bookmarks is bool ? bookmarks : defaults.bookmarks,
      browserHistory: browserHistory is bool
          ? browserHistory
          : defaults.browserHistory,
      notesFolder: notesFolder is String && notesFolder.isNotEmpty
          ? notesFolder
          : null,
      askAi: json['askAi'] == true,
      askService:
          AiService.values.asNameMap()[json['askService']] ??
          defaults.askService,
      askModel:
          askModel is String &&
              askModel.trim().isNotEmpty &&
              !AiService.looksLikeKey(askModel)
          ? askModel.trim()
          : null,
      // A file from before the welcome belongs to someone who has no
      // need of it.
      welcomed: json['welcomed'] != false,
    );
    return read.copyWith(
      keywords: Keywords.fromJson(
        json['keywords'],
        taken: {
          for (final search in read.webSearches) search.keyword,
          for (final snippet in read.snippets) snippet.keyword,
          for (final scene in read.scenes) scene.keyword,
          for (final script in read.scripts) script.keyword,
        }..remove(''),
      ),
    );
  }
}

/// [starts] with only the first for each scene.
List<T> _oneEach<T>(List<T> starts, String Function(T start) scene) {
  final seen = <String>{};
  return [
    for (final start in starts)
      if (seen.add(scene(start).toLowerCase())) start,
  ];
}

/// Settings as one small JSON file. With no [file] they last only as
/// long as this object, which is what tests want.
class SettingsStore {
  SettingsStore({File? file}) : _kept = file == null ? null : KeptFile(file);

  final KeptFile? _kept;
  Settings _unsaved = const Settings();

  /// Where settings that could not be read were put, for the user to
  /// look at or put back; null when there were none.
  String? get setAside => _kept?.setAside;

  /// The saved settings, or the defaults when there are none to read.
  /// With no file at all this is a new installation, which is yet to
  /// be welcomed.
  ///
  /// A file that is not settings is moved out of the way, and one that
  /// cannot be opened is left alone: either way the defaults are used
  /// and what was there is kept.
  Settings read() {
    final kept = _kept;
    if (kept == null) return _unsaved;
    if (!kept.exists) return const Settings(welcomed: false);
    return kept.read((text) {
          final json = jsonDecode(text);
          return json is Map<String, Object?> ? Settings.fromJson(json) : null;
        }) ??
        const Settings();
  }

  /// While settings nobody has read will not go aside, the change lasts
  /// only until the app closes.
  void write(Settings settings) {
    final kept = _kept;
    if (kept == null) {
      _unsaved = settings;
      return;
    }
    kept.write(const JsonEncoder.withIndent('  ').convert(settings.toJson()));
  }
}

final settingsProvider = NotifierProvider<SettingsController, Settings>(
  SettingsController.new,
);

class SettingsController extends Notifier<Settings> {
  @override
  Settings build() => ref.watch(settingsStoreProvider).read();

  /// Also goes back to Watson's own colours: a named scheme ignores the
  /// theme, so choosing a theme would otherwise change nothing.
  void setTheme(ThemeChoice theme) =>
      _save(state.copyWith(theme: theme, scheme: 'watson'));

  void setScheme(String id) => _save(state.copyWith(scheme: id));

  /// Adds [custom] and puts it in use.
  void addCustomScheme(CustomScheme custom) => _save(
    state.copyWith(
      customSchemes: [...state.customSchemes, custom],
      scheme: custom.id,
    ),
  );

  /// Puts [custom] in place of the one with its id.
  void changeCustomScheme(CustomScheme custom) => _save(
    state.copyWith(
      customSchemes: [
        for (final other in state.customSchemes)
          other.id == custom.id ? custom : other,
      ],
    ),
  );

  /// Forgets the scheme [id]; if it was in use, Watson's own is.
  void removeCustomScheme(String id) => _save(
    state.copyWith(
      customSchemes: [
        for (final other in state.customSchemes)
          if (other.id != id) other,
      ],
      scheme: state.scheme == id ? 'watson' : state.scheme,
    ),
  );

  void setWebSearches(List<WebSearch> searches) =>
      _save(state.copyWith(webSearches: searches));

  void setWebOffer(bool offer) => _save(state.copyWith(webOffer: offer));

  void setClipboardHistory(bool keep) =>
      _save(state.copyWith(clipboardHistory: keep));

  void setClipboardImages(bool keep) =>
      _save(state.copyWith(clipboardImages: keep));

  void setClipboardFiles(bool keep) =>
      _save(state.copyWith(clipboardFiles: keep));

  void setUnrecordedApps(List<String> apps) =>
      _save(state.copyWith(unrecordedApps: apps));

  void setSnippets(List<Snippet> snippets) =>
      _save(state.copyWith(snippets: snippets));

  /// With [starts] and [screens] in place of the starts there were;
  /// either way, the starts of scenes no longer there go.
  void setScenes(
    List<Scene> scenes, {
    List<SceneStart>? starts,
    List<ScreenStart>? screens,
  }) => _save(
    state.copyWith(
      scenes: scenes,
      sceneStarts: [
        for (final start in starts ?? state.sceneStarts)
          if (scenes.any((scene) => start.belongsTo(scene.name))) start,
      ],
      screenStarts: [
        for (final start in screens ?? state.screenStarts)
          if (scenes.any((scene) => start.belongsTo(scene.name))) start,
      ],
    ),
  );

  void setSceneStartsOn(bool on) => _save(state.copyWith(sceneStartsOn: on));

  void setTypedSnippets(bool on) => _save(state.copyWith(typedSnippets: on));

  void setSnippetPrefix(String prefix) =>
      _save(state.copyWith(snippetPrefix: prefix));

  void setScripts(List<ScriptCommand> scripts) =>
      _save(state.copyWith(scripts: scripts));

  void setOpenWindows(bool find) => _save(state.copyWith(openWindows: find));

  void setBrowserTabs(bool find) => _save(state.copyWith(browserTabs: find));

  void setBookmarks(bool find) => _save(state.copyWith(bookmarks: find));

  void setBrowserHistory(bool find) =>
      _save(state.copyWith(browserHistory: find));

  void setAskAi(bool ask) => _save(state.copyWith(askAi: ask));

  /// Each service has its own models, so the model goes back to the
  /// new one's own.
  void setAskService(AiService service) =>
      _save(state.copyWith(askService: service, askModel: null));

  /// Blank, or the service's own, is no choice of the user's. A key
  /// pasted here is not kept: the model stays as it was.
  void setAskModel(String model) {
    final trimmed = model.trim();
    if (AiService.looksLikeKey(trimmed)) return;
    _save(
      state.copyWith(
        askModel: trimmed.isEmpty || trimmed == state.askService.standardModel
            ? null
            : trimmed,
      ),
    );
  }

  void setKeywords(Keywords keywords) =>
      _save(state.copyWith(keywords: keywords));

  /// Null goes back to Watson's own folder.
  void setNotesFolder(String? folder) =>
      _save(state.copyWith(notesFolder: folder));

  void setFiles(bool files) => _save(state.copyWith(files: files));

  void setFileFolders(List<String> folders) =>
      _save(state.copyWith(fileFolders: folders));

  /// Everything at once, as when a settings file is brought in.
  void replace(Settings settings) => _save(settings);

  void setWelcomed() => _save(state.copyWith(welcomed: true));

  void setCheckForUpdates(bool check) =>
      _save(state.copyWith(checkForUpdates: check));

  void setCurrencyRates(bool fetch) =>
      _save(state.copyWith(currencyRates: fetch));

  void setRankByUse(bool rankByUse) =>
      _save(state.copyWith(rankByUse: rankByUse));

  /// Records the hotkey. Registering it is the bar's job; see
  /// `BarController.changeHotkey`.
  void setHotkey(Hotkey hotkey) => _save(state.copyWith(hotkey: hotkey));

  /// Settings that came from the folder kept in step with, which are
  /// not to be written back to it as changed here.
  void take(Settings settings) {
    state = settings;
    ref.read(settingsStoreProvider).write(settings);
  }

  void _save(Settings settings) {
    final before = state;
    state = settings;
    ref.read(settingsStoreProvider).write(settings);
    ref.read(settingsSyncProvider).changed(before, settings);
  }
}

/// Whether Watson starts when the user signs in, as the OS has it.
final signInLaunchEnabledProvider =
    AsyncNotifierProvider<SignInLaunchController, bool>(
      SignInLaunchController.new,
    );

class SignInLaunchController extends AsyncNotifier<bool> {
  @override
  Future<bool> build() => ref.watch(signInLaunchProvider).isEnabled();

  Future<void> set(bool enabled) async {
    final launch = ref.read(signInLaunchProvider);
    await launch.setEnabled(enabled);
    // Read back, so the switch shows what the OS actually holds.
    state = AsyncData(await launch.isEnabled());
  }
}
