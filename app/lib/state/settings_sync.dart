import 'dart:convert';
import 'dart:io';

import 'kept_file.dart';
import 'settings.dart';
import 'settings_file.dart';

/// Settings kept in step with other computers through a folder the user
/// picks, one that OneDrive, iCloud Drive or Dropbox keeps in step.
///
/// The folder holds one [SettingsFile], with the time each setting was
/// last changed beside it; the same times for this computer are kept in
/// [file]. Each setting goes whichever way it was changed last, so a
/// theme changed on one computer and a snippet on another both stay.
/// A list (snippets, scenes, web searches) is one setting.
///
/// Scripts never go into the folder or come out of it: a script is a
/// program, and whatever can write to the folder must not be able to
/// add one. Nor do the folders files and notes are found in, which are
/// this computer's own, or the welcome. Nor do the clipboard switches:
/// turning the history off deletes it, which no other computer should
/// do.
class SettingsSync {
  SettingsSync({File? file, int Function()? now})
    : _kept = file == null ? null : KeptFile(file),
      _now = now ?? (() => DateTime.now().millisecondsSinceEpoch) {
    _load();
  }

  final KeptFile? _kept;
  final int Function() _now;

  /// The folder kept in step with; null when there is none.
  String? get folder => _folder;
  String? _folder;

  /// When each setting was last changed here, in milliseconds.
  Map<String, int> _changed = {};

  /// What is wrong with the folder's file, in a sentence; null when
  /// nothing is.
  String? get problem => _problem;
  String? _problem;

  /// The folder's file as last read or written, and when it was last
  /// changed, so a file nobody has touched is not read again.
  String? _seen;
  DateTime? _seenModified;

  /// Whether what was last changed here has yet to reach the folder.
  bool get behind => _behind;
  bool _behind = false;

  /// The settings there were before a folder's were first taken.
  static const beforeSync = 'settings.before-sync.json';

  /// Settings that are never in the folder's file, whatever it holds.
  static const private = {
    'scripts',
    'fileFolders',
    'notesFolder',
    'welcomed',
    'clipboardHistory',
    'clipboardImages',
    'clipboardFiles',
    // Asking an AI sends what is typed away: it is turned on for each
    // computer by itself, as its key is kept on each by itself.
    'askAi',
    // A scene that starts by itself opens this computer's apps: each
    // computer lets scenes do so by itself, though their times sync.
    'sceneStartsOn',
    // Watching the keyboard for keywords is allowed on each computer
    // by itself; the prefix and the snippets sync.
    'typedSnippets',
  };

  /// Keys of the file that are not settings.
  static const _meta = {'format', 'version', 'changed'};

  /// Settings that go together: a model is one service's, so the two
  /// are changed, taken and kept as one, and a model typed on one
  /// computer never ends up with a service chosen on another.
  static const _together = {'askService', 'askModel'};

  /// [keys] with the rest of [_together] if any of it is among them.
  static Set<String> _withTogether(Iterable<String> keys) => {
    ...keys,
    if (keys.any(_together.contains)) ..._together,
  };

  File? get _file => _folder == null
      ? null
      : File('$_folder${Platform.pathSeparator}${SettingsFile.name}');

  /// Whether [folder] already has a settings file, so linking to it
  /// asks whose settings to keep.
  static bool hasFile(String folder) =>
      File('$folder${Platform.pathSeparator}${SettingsFile.name}').existsSync();

  /// Keeps [settings] in step with [folder] from now on. With [theirs]
  /// the folder's settings win wherever it has them; otherwise this
  /// computer's do, and are written there.
  ///
  /// Before the folder's are taken, those here are written beside
  /// [file] as `settings.before-sync.json`, so nothing is lost. One
  /// written before is kept: it holds the settings from before any
  /// folder's were taken.
  void link(String folder, Settings settings, {required bool theirs}) {
    final kept = _kept;
    if (theirs && kept != null) {
      final before = File(
        '${kept.file.parent.path}${Platform.pathSeparator}$beforeSync',
      );
      if (!before.existsSync()) {
        before.writeAsStringSync(SettingsFile.write(settings));
      }
    }
    _folder = folder;
    _changed = {};
    if (!theirs) {
      // Each starts above the time the folder has for it, so this
      // computer's win even over a clock that is ahead.
      final times = _read()?.$2 ?? const {};
      final now = _now();
      for (final key in _values(settings).keys) {
        final there = times[key] ?? 0;
        _changed[key] = now > there ? now : there + 1;
      }
    }
    _problem = null;
    _seen = null;
    _seenModified = null;
    _save();
  }

  /// Stops keeping settings in step. The folder's file stays.
  void unlink() {
    _folder = null;
    _problem = null;
    _seen = null;
    _seenModified = null;
    _behind = false;
    _changed = {};
    _save();
  }

  /// Notes the settings that differ between [before] and [after] as
  /// changed now, and writes them to the folder.
  void changed(Settings before, Settings after) {
    if (_folder == null) return;
    final old = _values(before);
    final now = _now();
    final values = _values(after);
    final changed = _withTogether(
      values.keys.where(
        (key) => jsonEncode(old[key]) != jsonEncode(values[key]),
      ),
    );
    // Those that go together share one time, the latest any of them
    // needs, so they are always taken together.
    final last = changed.fold(0, (last, key) {
      final time = _changed[key] ?? 0;
      return time > last ? time : last;
    });
    for (final key in changed) {
      // Later than the change it replaces, even one taken from a
      // computer whose clock is ahead.
      _changed[key] = now > last ? now : last + 1;
    }
    _save();
    push(after);
  }

  /// Writes [settings] to the folder, leaving there every setting that
  /// was changed later on another computer. Nothing is written over a
  /// file that cannot be read.
  void push(Settings settings) {
    final read = _read();
    if (read == null) {
      _behind = _folder != null;
      return;
    }
    final (theirs, times) = read;
    final ours = _values(settings);
    final out = <String, Object?>{
      for (final entry in theirs.entries)
        if (!_meta.contains(entry.key) && !private.contains(entry.key))
          entry.key: entry.value,
    };
    final changed = <String, int>{...times};
    ours.forEach((key, value) {
      final mine = _changed[key] ?? 0;
      if (!theirs.containsKey(key) || mine > _theirTime(times, key)) {
        out[key] = value;
        // Never 0, which a computer taking the folder's would read as
        // older than its own.
        changed[key] = mine > 0 ? mine : 1;
      }
    });
    final text = const JsonEncoder.withIndent('  ').convert({
      'format': 'watson-settings',
      'version': 1,
      ...out,
      'changed': changed,
    });
    _behind = false;
    if (text == _seen) return;
    final file = _file!;
    try {
      final temp = File('${file.path}.tmp');
      temp.writeAsStringSync(text, flush: true);
      temp.renameSync(file.path);
      _seen = text;
      // What another computer changed later is left in the file; until
      // it is taken here, the file must be read again.
      final untaken = ours.keys.any(
        (key) =>
            theirs.containsKey(key) &&
            _theirTime(times, key) >= (_changed[key] ?? 0) &&
            jsonEncode(theirs[key]) != jsonEncode(ours[key]),
      );
      _seenModified = untaken ? null : file.lastModifiedSync();
      _problem = null;
    } on FileSystemException {
      _problem = 'Nothing could be written in that folder.';
      _behind = true;
    }
  }

  /// The settings the folder has that were changed there later than
  /// here, put over [current] by [SettingsFile.read]; null when there
  /// are none, or the file is as it was last time. [settled] is then
  /// to be called with what was taken.
  Settings? pull(
    Settings current, {
    required bool Function(String path) folderExists,
    required bool onMac,
  }) {
    final file = _file;
    if (file == null) return null;
    final DateTime? modified;
    try {
      modified = file.existsSync() ? file.lastModifiedSync() : null;
    } on FileSystemException {
      return null;
    }
    if (modified != null && modified == _seenModified && _problem == null) {
      return null;
    }
    final read = _read();
    if (read == null) return null;
    final (theirs, times) = read;
    final ours = _values(current);
    // A file another computer wrote while this one's was on its way,
    // which the cloud kept in its place, lacks what was changed here.
    for (final key in ours.keys) {
      final mine = _changed[key] ?? 0;
      if (mine > 0 &&
          (!theirs.containsKey(key) || mine > _theirTime(times, key))) {
        _behind = true;
      }
    }
    final taken = <String, Object?>{};
    var noted = false;
    for (final entry in theirs.entries) {
      final key = entry.key;
      if (_meta.contains(key) || private.contains(key)) continue;
      if (!ours.containsKey(key)) continue;
      final there = _theirTime(times, key);
      final mine = _changed[key] ?? 0;
      // At the same time the folder's wins, so two computers that wrote
      // different values with one time still end the same.
      if (there < mine) continue;
      if (jsonEncode(entry.value) == jsonEncode(ours[key])) {
        // The same here already: only its later time is news, which a
        // change here must go above to reach the folder.
        if (there > mine) {
          _changed[key] = there;
          noted = true;
        }
        continue;
      }
      taken[key] = entry.value;
    }
    _seenModified = modified;
    if (noted) _save();
    if (taken.isEmpty) return null;
    return SettingsFile.read(
      jsonEncode({
        'format': 'watson-settings',
        'version': 1,
        ...current.toJson(),
        ...taken,
      }),
      current: current,
      folderExists: folderExists,
      onMac: onMac,
    );
  }

  /// Notes that [taken] came from the folder, so each setting it holds
  /// carries the time it had there and is not written back as new.
  void settled(Settings before, Settings taken) {
    final read = _parse(_seen);
    if (read == null) return;
    final (_, times) = read;
    final old = _values(before);
    _values(taken).forEach((key, value) {
      if (jsonEncode(old[key]) != jsonEncode(value)) {
        _changed[key] = _theirTime(times, key);
      }
    });
    _save();
  }

  /// [taken], which [pull] made from [before], put over [now] instead,
  /// so what was changed here while it was being taken stays, the same
  /// setting included.
  static Settings over(Settings before, Settings taken, Settings now) {
    if (identical(before, now)) return taken;
    final was = _json(before);
    final json = _json(now);
    bool changedHere(String key) =>
        jsonEncode(was[key]) != jsonEncode(json[key]);
    _json(taken).forEach((key, value) {
      // A setting changed here meanwhile is the later change: it stays,
      // with those that go together with it.
      if (jsonEncode(was[key]) != jsonEncode(value) &&
          !_withTogether([key]).any(changedHere)) {
        json[key] = value;
      }
    });
    return Settings.fromJson(json);
  }

  /// A setting in a file with no time for it, as one written by Export,
  /// counts as changed just after anything never changed here.
  static int _theirTime(Map<String, int> times, String key) => times[key] ?? 1;

  /// What the folder holds now: its settings and their times, or an
  /// empty file when there is none. Null, with [problem] saying why,
  /// when it is there but cannot be used.
  (Map<String, Object?>, Map<String, int>)? _read() {
    final file = _file;
    if (file == null) return null;
    final String text;
    try {
      if (!file.existsSync()) {
        _problem = null;
        _seen = null;
        return (const {}, const {});
      }
      text = file.readAsStringSync();
    } on FileSystemException {
      _problem = 'The settings file in that folder could not be opened.';
      return null;
    }
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      _problem =
          'The file ${SettingsFile.name} in that folder is not a settings '
          'file, so it is left alone.';
      return null;
    }
    if (json is! Map<String, Object?> || json['format'] != 'watson-settings') {
      _problem =
          'The file ${SettingsFile.name} in that folder is not a settings '
          'file, so it is left alone.';
      return null;
    }
    final version = json['version'];
    if (version is! int || version > 1) {
      _problem =
          'The settings in that folder are from a newer Watson. Update '
          'Watson on this computer.';
      return null;
    }
    _problem = null;
    _seen = text;
    return _parse(text);
  }

  static (Map<String, Object?>, Map<String, int>)? _parse(String? text) {
    if (text == null) return (const {}, const {});
    try {
      final json = jsonDecode(text);
      if (json is! Map<String, Object?>) return null;
      final changed = json['changed'];
      return (
        json,
        {
          if (changed is Map)
            for (final entry in changed.entries)
              if (entry.key is String && entry.value is int)
                entry.key as String: entry.value as int,
        },
      );
    } on FormatException {
      return null;
    }
  }

  /// The settings that go into the folder, as the file has them.
  static Map<String, Object?> _values(Settings settings) => {
    for (final entry in _json(settings).entries)
      if (!private.contains(entry.key)) entry.key: entry.value,
  };

  /// [settings] as a file has them, with no model as a blank one, so a
  /// model cleared is a change like any other, not a setting gone.
  static Map<String, Object?> _json(Settings settings) => {
    'askModel': '',
    ...settings.toJson(),
  };

  void _load() {
    final json = _kept?.read((text) {
      final json = jsonDecode(text);
      return json is Map<String, Object?> ? json : null;
    });
    if (json == null) return;
    final folder = json['folder'];
    final changed = json['changed'];
    _folder = folder is String && folder.isNotEmpty ? folder : null;
    _changed = {
      if (changed is Map)
        for (final entry in changed.entries)
          if (entry.key is String && entry.value is int)
            entry.key as String: entry.value as int,
    };
  }

  void _save() => _kept?.write(
    const JsonEncoder.withIndent('  ')
        .convert({'folder': ?_folder, 'changed': _changed}),
  );
}
