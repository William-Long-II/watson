import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../platform/platform.dart';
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
    this.scheme = 'watson',
  });

  final ThemeChoice theme;

  /// The id of the colour scheme; see `ui/schemes.dart`.
  final String scheme;
  final Hotkey hotkey;

  /// Whether what is opened most rises in the list and fills "Recent".
  final bool rankByUse;

  Settings copyWith({
    ThemeChoice? theme,
    Hotkey? hotkey,
    bool? rankByUse,
    String? scheme,
  }) {
    return Settings(
      theme: theme ?? this.theme,
      hotkey: hotkey ?? this.hotkey,
      rankByUse: rankByUse ?? this.rankByUse,
      scheme: scheme ?? this.scheme,
    );
  }

  Map<String, Object> toJson() => {
    'theme': theme.name,
    'hotkey': hotkey.toJson(),
    'rankByUse': rankByUse,
    'scheme': scheme,
  };

  /// Anything missing or not understood keeps its default, so a file
  /// from a newer or older version still loads.
  factory Settings.fromJson(Map<String, Object?> json) {
    const defaults = Settings();
    final rankByUse = json['rankByUse'];
    final scheme = json['scheme'];
    return Settings(
      theme: ThemeChoice.values.asNameMap()[json['theme']] ?? defaults.theme,
      hotkey: Hotkey.fromJson(json['hotkey']) ?? defaults.hotkey,
      rankByUse: rankByUse is bool ? rankByUse : defaults.rankByUse,
      scheme: scheme is String ? scheme : defaults.scheme,
    );
  }
}

/// Settings as one small JSON file. With no [file] they last only as
/// long as this object, which is what tests want.
class SettingsStore {
  SettingsStore({this.file});

  final File? file;
  Settings _unsaved = const Settings();

  /// The saved settings, or the defaults when there are none to read.
  Settings read() {
    final file = this.file;
    if (file == null) return _unsaved;
    if (!file.existsSync()) return const Settings();
    try {
      final json = jsonDecode(file.readAsStringSync());
      if (json is Map<String, Object?>) return Settings.fromJson(json);
    } on FormatException {
      // Falls through to the defaults; the next change rewrites the file.
    } on FileSystemException {
      // The same.
    }
    return const Settings();
  }

  void write(Settings settings) {
    final file = this.file;
    if (file == null) {
      _unsaved = settings;
      return;
    }
    try {
      file.parent.createSync(recursive: true);
      // Written beside the file and renamed, so a crash part-way leaves
      // the old one whole.
      final temp = File('${file.path}.tmp');
      temp.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(settings.toJson()),
        flush: true,
      );
      temp.renameSync(file.path);
    } on FileSystemException {
      // The choice still holds until the app closes.
    }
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

  void setRankByUse(bool rankByUse) =>
      _save(state.copyWith(rankByUse: rankByUse));

  /// Records the hotkey. Registering it is the bar's job; see
  /// `BarController.changeHotkey`.
  void setHotkey(Hotkey hotkey) => _save(state.copyWith(hotkey: hotkey));

  void _save(Settings settings) {
    state = settings;
    ref.read(settingsStoreProvider).write(settings);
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
