import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

/// How often and how recently each result was opened.
///
/// Kept as one small JSON file. A file that cannot be read is set aside
/// as `.corrupt`, never deleted, and counting starts again.
class UsageStore {
  UsageStore({this.file, DateTime Function()? now})
    : _now = now ?? DateTime.now {
    _load();
  }

  /// A use this old counts half as much as one made now.
  static const halfLife = Duration(days: 14);

  /// Something not opened for this long is forgotten: by then its
  /// uses count for nothing, and the file would only grow.
  static const forgotten = Duration(days: 365);

  /// Where counts are kept; null keeps them in memory only.
  final File? file;
  final DateTime Function() _now;
  final _entries = <String, _Entry>{};

  /// Notes that [id] was just opened, and saves.
  void record(String id) {
    final entry = _entries[id];
    _entries[id] = _Entry((entry?.count ?? 0) + 1, _now());
    _save();
  }

  /// Forgets everything, and saves.
  void clear() {
    _entries.clear();
    _save();
  }

  bool get isEmpty => _entries.isEmpty;

  /// Uses of [id], discounted by how long ago the last one was. Zero for
  /// something never opened.
  double weight(String id) {
    final entry = _entries[id];
    if (entry == null) return 0;
    final age = _now().difference(entry.last);
    if (age.isNegative) return entry.count.toDouble();
    return entry.count *
        math.pow(0.5, age.inMinutes / halfLife.inMinutes).toDouble();
  }

  void _load() {
    final file = this.file;
    if (file == null || !file.existsSync()) return;
    try {
      final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final entries = json['entries'] as Map<String, dynamic>;
      for (final MapEntry(:key, :value) in entries.entries) {
        final fields = value as Map<String, dynamic>;
        final last = DateTime.fromMillisecondsSinceEpoch(fields['last'] as int);
        // Left out here, and gone from the file at the next save.
        if (_now().difference(last) > forgotten) continue;
        _entries[key] = _Entry(fields['count'] as int, last);
      }
    } on Object {
      _entries.clear();
      try {
        file.renameSync('${file.path}.corrupt');
      } on FileSystemException {
        // Still unreadable next time; nothing is lost by leaving it.
      }
    }
  }

  void _save() {
    final file = this.file;
    if (file == null) return;
    final json = jsonEncode({
      'version': 1,
      'entries': {
        for (final MapEntry(:key, :value) in _entries.entries)
          key: {
            'count': value.count,
            'last': value.last.millisecondsSinceEpoch,
          },
      },
    });
    try {
      file.parent.createSync(recursive: true);
      // Write beside the file and rename, so a crash mid-write leaves
      // the old file whole.
      final temp = File('${file.path}.tmp')..writeAsStringSync(json);
      temp.renameSync(file.path);
    } on FileSystemException {
      // Ranking falls back to match quality; opening the result goes on.
    }
  }
}

class _Entry {
  const _Entry(this.count, this.last);
  final int count;
  final DateTime last;
}
