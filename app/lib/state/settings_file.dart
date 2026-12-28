import 'dart:convert';

import '../scripts/script_command.dart';
import 'settings.dart';

/// Settings as a file to carry to another computer: what `settings.json`
/// holds, marked as Watson's so that some other JSON is not taken for it.
abstract final class SettingsFile {
  static const name = 'watson-settings.json';
  static const _format = 'watson-settings';

  static String write(Settings settings) =>
      const JsonEncoder.withIndent('  ')
          .convert({'format': _format, 'version': 1, ...settings.toJson()});

  /// The settings in [text], fitted to this computer. Throws a
  /// [FormatException] that says why when it is not a settings file.
  ///
  /// Folders come from another computer, so only those [folderExists]
  /// here are kept, and with none left the choice stays as [current]
  /// has it. A hotkey that needs Cmd is kept only [onMac]. Whoever has
  /// settings to bring in has no need of the welcome.
  ///
  /// Scripts are not taken: a script is a program that runs as its
  /// keyword is typed, and a file from someone else should not be able
  /// to add one. [scriptsIn] says which were left out. Nor is whether
  /// questions may be sent to an AI, whether scenes may start by
  /// themselves, or whether snippets expand as they are typed: those
  /// are turned on here, by hand.
  static Settings read(
    String text, {
    required Settings current,
    required bool Function(String path) folderExists,
    required bool onMac,
  }) {
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      throw const FormatException('That file is not a settings file.');
    }
    if (json is! Map<String, Object?> || json['format'] != _format) {
      throw const FormatException('That file is not a settings file.');
    }
    final version = json['version'];
    if (version is! int || version > 1) {
      throw const FormatException(
        'That file is from a newer Watson. Update this one first.',
      );
    }

    final read = Settings.fromJson(json);
    final folders = read.fileFolders?.where(folderExists).toList();
    final notes = read.notesFolder;
    return read.copyWith(
      hotkey: read.hotkey.cmd && !onMac ? current.hotkey : null,
      scripts: current.scripts,
      askAi: current.askAi,
      sceneStartsOn: current.sceneStartsOn,
      typedSnippets: current.typedSnippets,
      fileFolders: folders == null || folders.isEmpty
          ? current.fileFolders
          : folders,
      notesFolder: notes != null && folderExists(notes)
          ? notes
          : current.notesFolder,
      welcomed: true,
    );
  }

  /// The scripts in [text] that [current] does not already have; none
  /// when it is not a settings file.
  static List<ScriptCommand> scriptsIn(
    String text, {
    required Settings current,
  }) {
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      return const [];
    }
    if (json is! Map<String, Object?>) return const [];
    final here = {for (final s in current.scripts) jsonEncode(s.toJson())};
    return [
      for (final script in Settings.fromJson(json).scripts)
        if (!here.contains(jsonEncode(script.toJson()))) script,
    ];
  }
}
