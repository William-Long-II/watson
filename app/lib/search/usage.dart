import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import '../state/kept_file.dart';

/// How often and how recently each result was opened, and after what
/// was typed: so `c` can come to mean Calendar for one person and
/// Chrome for another.
///
/// Kept as one small JSON file, as a [KeptFile]: one that cannot be
/// read is set aside, never deleted, and counting starts again.
class UsageStore {
  UsageStore({File? file, DateTime Function()? now})
    : _kept = file == null ? null : KeptFile(file),
      _now = now ?? DateTime.now {
    _load();
  }

  /// Where counts are kept; null keeps them in memory only.
  final KeptFile? _kept;

  /// Where counts that could not be read were put, if they were.
  String? get setAside => _kept?.setAside;

  /// A use this old counts half as much as one made now.
  static const halfLife = Duration(days: 14);

  /// Something not opened for this long is forgotten: by then its
  /// uses count for nothing, and the file would only grow.
  static const forgotten = Duration(days: 365);

  /// The longest start of what was typed that is learned from: past
  /// this the letters have usually said enough. Only the first word
  /// counts, so what is searched for after a keyword is not kept.
  static const learnedLength = 4;

  /// The most pairs of what was typed and what was opened that are
  /// kept; the longest unused go first.
  static const learnedLimit = 1000;

  final DateTime Function() _now;
  final _entries = <String, _Entry>{};

  /// By what was typed, then by id.
  final _after = <String, Map<String, _Entry>>{};

  /// Notes that [id] was just opened, after [typed], and saves.
  void record(String id, {String typed = ''}) {
    final now = _now();
    _entries[id] = _bump(_entries[id], now);
    final start = _start(typed);
    for (var length = 1; length <= start.length; length++) {
      final ids = _after.putIfAbsent(start.substring(0, length), () => {});
      ids[id] = _bump(ids[id], now);
    }
    _trim();
    _save();
  }

  static _Entry _bump(_Entry? entry, DateTime now) =>
      _Entry((entry?.count ?? 0) + 1, now);

  /// What is learned from: the first word, lower case, at most
  /// [learnedLength] long.
  static String _start(String typed) {
    final text = typed.trimLeft().toLowerCase();
    final space = text.indexOf(_space);
    final word = space < 0 ? text.length : space;
    return text.substring(0, math.min(word, learnedLength));
  }

  static final _space = RegExp(r'\s');

  /// Forgets everything, and saves.
  void clear() {
    _entries.clear();
    _after.clear();
    _save();
    _kept?.dropSetAside();
  }

  bool get isEmpty => _entries.isEmpty;

  /// Uses of [id], discounted by how long ago the last one was. Zero for
  /// something never opened.
  double weight(String id) => _weigh(_entries[id]);

  /// For a query starting as [typed] does: how much each id was used
  /// after that same start, discounted as [weight] is. Null when
  /// nothing has been learned for it.
  double Function(String id)? weightsAfter(String typed) {
    final ids = _after[_start(typed)];
    if (ids == null) return null;
    return (id) => _weigh(ids[id]);
  }

  double _weigh(_Entry? entry) {
    if (entry == null) return 0;
    final age = _now().difference(entry.last);
    if (age.isNegative) return entry.count.toDouble();
    return entry.count *
        math.pow(0.5, age.inMinutes / halfLife.inMinutes).toDouble();
  }

  /// Keeps [learnedLimit] pairs at most, the most lately used.
  void _trim() {
    final pairs = [
      for (final MapEntry(key: typed, value: ids) in _after.entries)
        for (final MapEntry(key: id, value: entry) in ids.entries)
          (typed, id, entry.last),
    ];
    if (pairs.length <= learnedLimit) return;
    pairs.sort((a, b) => b.$3.compareTo(a.$3));
    for (final (typed, id, _) in pairs.skip(learnedLimit)) {
      final ids = _after[typed]!..remove(id);
      if (ids.isEmpty) _after.remove(typed);
    }
  }

  void _load() {
    final read = _kept?.read((text) {
      final json = jsonDecode(text) as Map<String, dynamic>;
      final entries = _read(json['entries'] as Map<String, dynamic>, {});
      final learned = <String, Map<String, _Entry>>{};
      // Files from before anything was learned have none.
      final after = json['after'] as Map<String, dynamic>? ?? const {};
      for (final MapEntry(:key, :value) in after.entries) {
        final ids = _read(value as Map<String, dynamic>, {});
        if (ids.isNotEmpty) learned[key] = ids;
      }
      return (entries, learned);
    });
    if (read == null) return;
    _entries.addAll(read.$1);
    _after.addAll(read.$2);
  }

  /// Fills [into] from [json], leaving out what is [forgotten]; it is
  /// gone from the file at the next save.
  Map<String, _Entry> _read(
    Map<String, dynamic> json,
    Map<String, _Entry> into,
  ) {
    for (final MapEntry(:key, :value) in json.entries) {
      final fields = value as Map<String, dynamic>;
      final last = DateTime.fromMillisecondsSinceEpoch(fields['last'] as int);
      if (_now().difference(last) > forgotten) continue;
      into[key] = _Entry(fields['count'] as int, last);
    }
    return into;
  }

  static Map<String, Object> _write(Map<String, _Entry> entries) => {
    for (final MapEntry(:key, :value) in entries.entries)
      key: {'count': value.count, 'last': value.last.millisecondsSinceEpoch},
  };

  void _save() {
    final kept = _kept;
    if (kept == null) return;
    // Not saved, ranking falls back to match quality; opening the
    // result goes on.
    kept.write(
      jsonEncode({
        'version': 2,
        'entries': _write(_entries),
        'after': {
          for (final MapEntry(:key, :value) in _after.entries)
            key: _write(value),
        },
      }),
    );
  }
}

class _Entry {
  const _Entry(this.count, this.last);
  final int count;
  final DateTime last;
}
