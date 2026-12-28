import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../platform/platform.dart';
import 'scene.dart';
import 'scene_start.dart';

/// What a run of a scene came to: how many of its lines opened.
typedef SceneRun = ({int opened, int of});

/// What this computer knows of each start: since when its times count,
/// and the last time it was due, run or missed. Kept beside the
/// settings but never in them, so it is neither synced nor exported.
class StartRecord {
  StartRecord({this._file}) {
    _read();
  }

  final File? _file;

  /// Since when scenes may start by themselves here; null while they
  /// may not.
  DateTime? onSince;

  final _entries = <String, StartEntry>{};

  static String _key(String scene) => scene.toLowerCase();

  StartEntry? entry(String scene) => _entries[_key(scene)];

  void put(String scene, StartEntry entry) => _entries[_key(scene)] = entry;

  /// Forgets the starts of scenes not among [scenes]; true when there
  /// were any.
  bool keepOnly(Iterable<String> scenes) {
    final kept = {for (final scene in scenes) _key(scene)};
    final before = _entries.length;
    _entries.removeWhere((key, _) => !kept.contains(key));
    return _entries.length != before;
  }

  void _read() {
    final file = _file;
    if (file == null) return;
    try {
      final json = jsonDecode(file.readAsStringSync());
      if (json is! Map) return;
      final on = json['onSince'];
      onSince = on is int ? DateTime.fromMillisecondsSinceEpoch(on) : null;
      final starts = json['starts'];
      if (starts is! Map) return;
      for (final MapEntry(:key, :value) in starts.entries) {
        if (key is String) {
          if (StartEntry.fromJson(value) case final entry?) {
            _entries[key] = entry;
          }
        }
      }
    } on FileSystemException {
      // None yet: nothing has started by itself here.
    } on FormatException {
      // Not readable: begun afresh, so nothing due before now runs.
    }
  }

  void save() {
    final file = _file;
    if (file == null) return;
    // Written beside the file and renamed, so a power cut part-way
    // leaves the old one whole.
    final temp = File('${file.path}.new');
    try {
      temp.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert({
          'onSince': ?onSince?.millisecondsSinceEpoch,
          'starts': {
            for (final MapEntry(:key, :value) in _entries.entries)
              key: value.toJson(),
          },
        }),
        flush: true,
      );
      temp.renameSync(file.path);
    } on FileSystemException {
      // Kept in memory while Watson runs.
    }
  }
}

/// One start's record; see [StartRecord].
class StartEntry {
  const StartEntry({
    required this.setting,
    required this.armed,
    this.due,
    this.missed = false,
  });

  /// [SceneStart.setting] when the record was made.
  final String setting;

  /// Since when its times count: when it was first seen as it is.
  final DateTime armed;

  /// [SceneStart.dueId] of the last time it was due and handled.
  final String? due;

  /// Whether that time was missed, for being too long ago.
  final bool missed;

  Map<String, Object> toJson() => {
    'setting': setting,
    'armed': armed.millisecondsSinceEpoch,
    'due': ?due,
    'missed': missed,
  };

  static StartEntry? fromJson(Object? json) {
    if (json is! Map) return null;
    final setting = json['setting'];
    final armed = json['armed'];
    final due = json['due'];
    if (setting is! String || armed is! int) return null;
    return StartEntry(
      setting: setting,
      armed: DateTime.fromMillisecondsSinceEpoch(armed),
      due: due is String ? due : null,
      missed: json['missed'] == true,
    );
  }

  /// When the missed time was, in words, such as "Monday 09:00"; null
  /// unless the last time was missed.
  String? get missedWords {
    final due = this.due;
    if (!missed || due == null) return null;
    final parts = due.split(' ');
    final date = DateTime.tryParse(parts.first);
    if (date == null || parts.length != 2) return null;
    return '${SceneStart.dayName(date.weekday)} ${parts.last}';
  }
}

/// Starts scenes at the times set for them, on a computer where that
/// is turned on, and says so in a notification.
///
/// One timer, set for the next time any start is due and never longer
/// than [longestWait]: timers stop while the computer sleeps on some
/// systems, and the clock may be changed. Nothing runs while the
/// screen is locked or the computer asleep: once it is back, a time
/// less than [grace] ago still runs, and an older one is missed.
class SceneStarter {
  SceneStarter({
    required this.record,
    required this.desktop,
    required this._now,
    required this._start,
    required this._busy,
    this.settle = const Duration(seconds: 10),
    LocalTime? local,
  }) : _local = local ?? DateTime.new;

  final StartRecord record;
  final Desktop desktop;
  final DateTime Function() _now;
  final Future<SceneRun> Function(Scene scene) _start;

  /// Whether a scene is starting already, or started a moment ago.
  final bool Function(Scene scene) _busy;
  final LocalTime _local;

  /// How long after Watson starts, the computer wakes or the screen is
  /// unlocked before the times are looked at: screens and the network
  /// take a moment to come back.
  final Duration settle;

  static const grace = Duration(minutes: 30);
  static const longestWait = Duration(minutes: 15);

  /// How far ahead of the clock a handled time still counts: one
  /// handled while the clock was briefly far ahead must not hold the
  /// starts back until then.
  static const handledAhead = Duration(days: 2);

  var _scenes = const <Scene>[];
  var _starts = const <SceneStart>[];
  var _on = false;
  var _begun = false;
  var _locked = false;
  var _asleep = false;
  Timer? _timer;
  Timer? _settling;

  /// From a wake or unlock until the settle is over and the lock asked
  /// again: nothing starts meanwhile, whatever else looks.
  var _unsettled = false;
  var _checking = false;
  var _again = false;

  /// Whether a timer is set; for tests.
  bool get waiting => _timer?.isActive ?? false;

  /// Takes the scenes and starts as Settings now have them.
  void update({
    required List<Scene> scenes,
    required List<SceneStart> starts,
    required bool on,
  }) {
    _scenes = scenes;
    _starts = starts;
    // Kept from one run of Watson to the next, so a time that came
    // while it was closed still counts.
    if (on != (record.onSince != null)) {
      record.onSince = on ? _now() : null;
      record.save();
    }
    _on = on;
    _arm();
    if (_begun) _schedule();
  }

  /// Watson has started: looks at the times once things settle.
  Future<void> begin() async {
    _locked = await _isLocked();
    _begun = true;
    _schedule();
    _afterSettling(lookAtLock: false);
  }

  void onEvent(BarWindowEvent event) {
    switch (event) {
      case ComputerSleeping():
        _asleep = true;
        _settling?.cancel();
      case ComputerWoke():
        _asleep = false;
        _afterSettling(lookAtLock: true);
      case ScreenLocked():
        _locked = true;
        _settling?.cancel();
      case ScreenUnlocked():
        _locked = false;
        _afterSettling(lookAtLock: false);
      case ClockChanged():
        _schedule();
        unawaited(check());
      default:
        break;
    }
  }

  void dispose() {
    _timer?.cancel();
    _settling?.cancel();
  }

  Future<bool> _isLocked() async {
    try {
      return await desktop.isLocked();
    } on Exception {
      return false;
    }
  }

  void _afterSettling({required bool lookAtLock}) {
    if (!_begun) return;
    _settling?.cancel();
    _unsettled = true;
    late final Timer timer;
    timer = _settling = Timer(settle, () async {
      // The lock is told of as it happens, but asked again after a
      // sleep in case the telling came while Watson was not listening.
      if (lookAtLock) _locked = await _isLocked();
      // A later wake or unlock has its own settle.
      if (!identical(_settling, timer)) return;
      _unsettled = false;
      _schedule();
      await check();
    });
  }

  /// The starts whose scene is there.
  Iterable<(SceneStart, Scene)> get _live sync* {
    for (final start in _starts) {
      for (final scene in _scenes) {
        if (start.belongsTo(scene.name)) {
          yield (start, scene);
          break;
        }
      }
    }
  }

  /// Gives each start a record; a start changed since its record was
  /// made is a new one, whose times before now do not count.
  void _arm() {
    var changed = false;
    final now = _now();
    for (final (start, scene) in _live) {
      final entry = record.entry(scene.name);
      if (entry == null || entry.setting != start.setting) {
        record.put(scene.name, StartEntry(setting: start.setting, armed: now));
        changed = true;
      }
    }
    if (record.keepOnly([for (final (_, scene) in _live) scene.name])) {
      changed = true;
    }
    if (changed) record.save();
  }

  void _schedule() {
    _timer?.cancel();
    _timer = null;
    if (!_on) return;
    final now = _now();
    DateTime? next;
    for (final (start, _) in _live) {
      final due = start.nextDue(now, local: _local);
      if (due != null && (next == null || due.isBefore(next))) next = due;
    }
    if (next == null) return;
    var wait = next.difference(now);
    if (wait > longestWait) wait = longestWait;
    // Never early by the wall clock, which a timer does not follow.
    if (wait < const Duration(seconds: 1)) wait = const Duration(seconds: 1);
    _timer = Timer(wait, () async {
      _timer = null;
      await check();
      _schedule();
    });
  }

  /// Runs each scene whose time has come since it was last looked at,
  /// once, if it came less than [grace] ago.
  Future<void> check() async {
    if (_checking) {
      _again = true;
      return;
    }
    _checking = true;
    try {
      do {
        _again = false;
        await _checkOnce();
      } while (_again);
    } finally {
      _checking = false;
    }
  }

  bool get _mayStart => _on && _begun && !_locked && !_asleep && !_unsettled;

  /// The time of [start] due now and not handled yet, or null.
  ({DateTime due, String id})? _dueNow(SceneStart start, StartEntry entry) {
    final now = _now();
    final last = start.lastDue(now, local: _local);
    if (last == null) return null;
    if (last.due.isBefore(entry.armed)) return null;
    final since = record.onSince;
    if (since != null && last.due.isBefore(since)) return null;
    final id = start.dueId(last.date);
    // Ids sort as times do. One at or after this time has been handled,
    // as when the clock was put back, unless it is far ahead.
    final handled = entry.due;
    if (handled != null &&
        handled.compareTo(id) >= 0 &&
        handled.compareTo(start.dueId(now.add(handledAhead))) <= 0) {
      return null;
    }
    return (due: last.due, id: id);
  }

  Future<void> _checkOnce() async {
    if (!_mayStart) return;
    final due = <(SceneStart, Scene, DateTime)>[];
    for (final (start, scene) in _live) {
      final entry = record.entry(scene.name);
      if (entry == null) continue;
      final time = _dueNow(start, entry);
      if (time == null) continue;
      if (_now().difference(time.due) > grace) {
        _handled(scene, entry, time.id, missed: true);
      } else {
        due.add((start, scene, time.due));
      }
    }
    for (final (start, scene, at) in due) {
      // A scene before this one may have taken a while to start, and
      // the switch, the lock or the start changed meanwhile.
      if (!_mayStart) return;
      final entry = record.entry(scene.name);
      if (entry == null || entry.setting != start.setting) continue;
      final time = _dueNow(start, entry);
      if (time == null || time.due != at) continue;
      final missed = _now().difference(at) > grace;
      // Written before the scene starts, so nothing runs it twice.
      _handled(scene, entry, time.id, missed: missed);
      if (missed || _busy(scene)) continue;
      final SceneRun run;
      try {
        run = await _start(scene);
      } on Exception {
        continue;
      }
      await _tell(scene, start, at, run);
    }
  }

  void _handled(
    Scene scene,
    StartEntry entry,
    String id, {
    required bool missed,
  }) {
    record.put(
      scene.name,
      StartEntry(
        setting: entry.setting,
        armed: entry.armed,
        due: id,
        missed: missed,
      ),
    );
    record.save();
  }

  Future<void> _tell(
    Scene scene,
    SceneStart start,
    DateTime due,
    SceneRun run,
  ) async {
    final now = _now();
    final late = now.difference(due) >= const Duration(minutes: 1);
    final failed = run.of - run.opened;
    final body = [
      late ? 'Due at ${start.at}, started late at ${_clock(now)}' : start.words,
      if (failed > 0)
        '$failed of ${run.of} ${run.of == 1 ? 'thing' : 'things'} '
            'didn\'t open',
    ].join('. ');
    try {
      await desktop.notify(
        'Watson started “${scene.name}”',
        '$body.',
        tag: scene.name,
      );
    } on Exception {
      // The scene has started all the same.
    }
  }

  static String _clock(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:'
      '${t.minute.toString().padLeft(2, '0')}';
}
