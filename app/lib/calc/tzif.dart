import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'zones.dart';

/// Time zones from the compiled tz files macOS and Linux keep, read in
/// the background the first time a time is asked about.
class TzifZoneData implements ZoneData {
  TzifZoneData({this.folder = '/usr/share/zoneinfo'});

  final String folder;
  Map<String, Zone> _zones = const {};
  bool _wanted = false;
  bool _loaded = false;
  Future<bool>? _loading;

  @override
  List<String> zones = const [];

  @override
  Duration? offsetAt(String zone, DateTime utc) => _zones[zone]?.offsetAt(utc);

  @override
  void want() => _wanted = true;

  @override
  Future<bool> loadIfWanted() {
    if (!_wanted || _loaded) return Future.value(false);
    final folder = this.folder;
    return _loading ??= Isolate.run(() => readAll(folder))
        .then((read) {
          _zones = read;
          zones = read.keys.toList();
          return true;
        })
        .whenComplete(() => _loaded = true);
  }

  /// Every zone under [folder]'s region folders that reads as one.
  static Map<String, Zone> readAll(String folder) {
    final zones = <String, Zone>{};
    for (final region in zoneRegions) {
      final directory = Directory('$folder/$region');
      if (!directory.existsSync()) continue;
      // A folder that cannot be listed, or a file that is not a zone or
      // is cut short, is passed over.
      try {
        for (final file in directory.listSync(recursive: true)) {
          if (file is! File) continue;
          try {
            final zone = Zone.parse(file.readAsBytesSync());
            if (zone == null) continue;
            final name = file.path.substring(folder.length + 1);
            zones[name.replaceAll(Platform.pathSeparator, '/')] = zone;
          } on Object {
            continue;
          }
        }
      } on FileSystemException {
        continue;
      }
    }
    return zones;
  }
}

/// One zone's offsets: when they changed, and the rule after the last.
class Zone {
  Zone(this._changes, this._offsets, this._first, this._rule);

  /// Seconds since 1970 of each change, and the offset from then on.
  final List<int> _changes;
  final List<Duration> _offsets;

  /// The offset before the first change.
  final Duration _first;
  final PosixRule? _rule;

  Duration offsetAt(DateTime utc) {
    final seconds = utc.millisecondsSinceEpoch ~/ 1000;
    if (_changes.isEmpty || seconds >= _changes.last) {
      final rule = _rule;
      if (rule != null) return rule.offsetAt(utc);
      return _offsets.isEmpty ? _first : _offsets.last;
    }
    if (seconds < _changes.first) return _first;
    // The last change at or before [seconds].
    var low = 0;
    var high = _changes.length - 1;
    while (low < high) {
      final middle = (low + high + 1) ~/ 2;
      if (_changes[middle] <= seconds) {
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    return _offsets[low];
  }

  /// A version 2 or later TZif file, or null if [bytes] is not one.
  static Zone? parse(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    bool magic(int at) =>
        bytes.length >= at + 44 &&
        String.fromCharCodes(bytes.sublist(at, at + 4)) == 'TZif';
    if (!magic(0) || bytes[4] < 0x32) return null;
    int count(int header, int index) => data.getUint32(header + 20 + index * 4);
    int skip(int header, int timeSize) =>
        header +
        44 +
        count(header, 3) * (timeSize + 1) +
        count(header, 4) * 6 +
        count(header, 5) +
        count(header, 2) * (timeSize + 4) +
        count(header, 1) +
        count(header, 0);

    // The first block, with 32-bit times, is for old readers.
    final header = skip(0, 4);
    if (!magic(header)) return null;
    final times = count(header, 3);
    final types = count(header, 4);
    var at = header + 44;
    final changes = [for (var i = 0; i < times; i++) data.getInt64(at + i * 8)];
    at += times * 8;
    final indexes = bytes.sublist(at, at + times);
    at += times;
    final offsets = [
      for (var i = 0; i < types; i++)
        Duration(seconds: data.getInt32(at + i * 6)),
    ];
    if (offsets.isEmpty) return null;

    final end = skip(header, 8);
    final footer = end < bytes.length
        ? String.fromCharCodes(bytes.sublist(end)).trim()
        : '';
    return Zone(
      changes,
      [for (final index in indexes) offsets[index]],
      offsets.first,
      PosixRule.parse(footer),
    );
  }
}

/// A POSIX TZ rule such as `PST8PDT,M3.2.0,M11.1.0`, which says a
/// zone's offset after its last listed change.
class PosixRule {
  PosixRule(this.standard, this.summer, this.start, this.end);

  final Duration standard;
  final Duration? summer;

  /// When summer time starts and ends: month, week (5 is the last), day
  /// of the week (0 is Sunday), and the time of day on the clock.
  final (int, int, int, Duration)? start;
  final (int, int, int, Duration)? end;

  /// Null for a rule this does not read, such as one given in Julian
  /// days, which no zone in use has.
  static PosixRule? parse(String rule) {
    final match = RegExp(
      r'^(?:<[^>]+>|[A-Za-z]+)([+-]?[\d:]+)'
      r'(?:(?:<[^>]+>|[A-Za-z]+)([+-]?[\d:]+)?'
      r',M(\d+)\.(\d)\.(\d)(?:/([+-]?[\d:]+))?'
      r',M(\d+)\.(\d)\.(\d)(?:/([+-]?[\d:]+))?)?$',
    ).firstMatch(rule);
    if (match == null) return null;
    // POSIX counts west of Greenwich as positive.
    final standard = -_hours(match[1]!);
    if (match[3] == null) return PosixRule(standard, null, null, null);
    final summer = match[2] == null
        ? standard + const Duration(hours: 1)
        : -_hours(match[2]!);
    (int, int, int, Duration) when(int i) => (
      int.parse(match[i]!),
      int.parse(match[i + 1]!),
      int.parse(match[i + 2]!),
      match[i + 3] == null ? const Duration(hours: 2) : _hours(match[i + 3]!),
    );
    return PosixRule(standard, summer, when(3), when(7));
  }

  Duration offsetAt(DateTime utc) {
    final summer = this.summer;
    final start = this.start;
    final end = this.end;
    if (summer == null || start == null || end == null) return standard;
    // Summer starts on the standard clock and ends on the summer one.
    final begins = _day(utc.year, start).subtract(standard);
    final ends = _day(utc.year, end).subtract(summer);
    final inSummer = begins.isBefore(ends)
        ? !utc.isBefore(begins) && utc.isBefore(ends)
        : !utc.isBefore(begins) || utc.isBefore(ends);
    return inSummer ? summer : standard;
  }

  /// The clock time [when] names in [year], as if the clock were UTC.
  static DateTime _day(int year, (int, int, int, Duration) when) {
    final (month, week, weekday, time) = when;
    final first = DateTime.utc(year, month);
    var day = 1 + (weekday - first.weekday % 7 + 7) % 7 + (week - 1) * 7;
    final last = DateTime.utc(year, month + 1, 0).day;
    while (day > last) {
      day -= 7;
    }
    return DateTime.utc(year, month, day).add(time);
  }

  /// `8`, `-5:30` or `2:00:00` as a span.
  static Duration _hours(String written) {
    final negative = written.startsWith('-');
    final parts = written.replaceFirst(RegExp('^[+-]'), '').split(':');
    final span = Duration(
      hours: int.parse(parts[0]),
      minutes: parts.length > 1 ? int.parse(parts[1]) : 0,
      seconds: parts.length > 2 ? int.parse(parts[2]) : 0,
    );
    return negative ? -span : span;
  }
}
