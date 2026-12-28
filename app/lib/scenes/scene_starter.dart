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

  /// The screens other than built-in ones that were connected when
  /// Watson last looked, by [Screen.id]; null before it first has.
  Set<String>? screens;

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
      final seen = json['screens'];
      if (seen is List) screens = {...seen.whereType<String>()};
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
          'screens': ?(screens?.toList()?..sort()),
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

/// Starts scenes at the times set for them and as the screens chosen
/// for them connect, on a computer where that is turned on, and says
/// so in a notification.
///
/// One timer, set for the next time any start is due and never longer
/// than [longestWait]: timers stop while the computer sleeps on some
/// systems, and the clock may be changed. Screens are never polled:
/// they are looked at when the system says they changed, when Watson
/// starts and when the computer wakes. Nothing runs while the screen is
/// locked or the computer asleep: once it is back, a time or a screen
/// connected less than [grace] ago still runs, and an older one is not.
class SceneStarter {
  SceneStarter({
    required this.record,
    required this.desktop,
    required this._now,
    required this._start,
    required this._busy,
    this.settle = const Duration(seconds: 10),
    this.steady = const Duration(seconds: 5),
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

  /// How long a screen must stay connected before it counts: cables
  /// and docks come and go for a moment as they are plugged in.
  final Duration steady;

  static const grace = Duration(minutes: 30);
  static const longestWait = Duration(minutes: 15);

  /// How far ahead of the clock a handled time still counts: one
  /// handled while the clock was briefly far ahead must not hold the
  /// starts back until then.
  static const handledAhead = Duration(days: 2);

  var _scenes = const <Scene>[];
  var _starts = const <SceneStart>[];
  var _screenStarts = const <ScreenStart>[];
  var _on = false;
  var _begun = false;
  var _locked = false;
  var _asleep = false;
  Timer? _timer;
  Timer? _settling;
  Timer? _steadying;

  /// The screens connected at the last look, and the starts of those
  /// that came since, each with when its screen was connected, while
  /// the scene waits for the user. Kept per start, not per screen, so a
  /// scene already started is not started again for the same coming.
  var _present = const <String>{};
  final _came = <({String scene, String screen}), DateTime>{};
  var _screensUnseen = false;

  /// When the screens first changed while they could not be looked at,
  /// so one connected then counts from then, not from the look.
  DateTime? _changedUnseen;

  /// Whether the displays are off, the computer awake.
  var _dark = false;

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
    List<ScreenStart> screens = const [],
    required bool on,
  }) {
    _scenes = scenes;
    _starts = starts;
    _screenStarts = screens;
    // A screen that came while scenes could not start does not start
    // one once they can.
    if (!on) _came.clear();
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
    _afterSettling(lookAtLock: false, lookAtScreens: true);
  }

  void onEvent(BarWindowEvent event) {
    switch (event) {
      case ComputerSleeping():
        _asleep = true;
        _settling?.cancel();
        // The screens as they were before sleep are kept, so one that
        // goes dark and comes back as the computer sleeps and wakes
        // does not count as connected.
        _steadying?.cancel();
      case ComputerWoke():
        // The displays may stay off: a computer can wake by itself.
        // Only their coming on clears [_dark].
        _asleep = false;
        _afterSettling(lookAtLock: true, lookAtScreens: true);
      case ScreensAsleep():
        // As for sleep: a monitor that drops off as the displays turn
        // off and comes back with them was not connected.
        _dark = true;
        _steadying?.cancel();
      case ScreensAwake():
        if (!_dark) break;
        _dark = false;
        _afterSettling(lookAtLock: false, lookAtScreens: true);
      case ScreensChanged():
        if (!_begun || _asleep || _dark) break;
        // Screens come back one by one after a wake: looked at once the
        // settle is over, not before.
        if (_unsettled) {
          _screensUnseen = true;
          _changedUnseen ??= _now();
          break;
        }
        // Looked at once they have stayed as they are for a moment.
        _steadying?.cancel();
        _steadying = Timer(steady, () => unawaited(_lookAtScreens()));
      case ScreenLocked():
        // The settle after a wake goes on: nothing starts while locked,
        // and screens connected meanwhile are looked at as they come.
        _locked = true;
      case ScreenUnlocked():
        _locked = false;
        // Unlocking needs the displays on, should their coming on not
        // have been told.
        final wasDark = _dark;
        _dark = false;
        _afterSettling(lookAtLock: false, lookAtScreens: wasDark);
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
    _steadying?.cancel();
  }

  Future<bool> _isLocked() async {
    try {
      return await desktop.isLocked();
    } on Exception {
      return false;
    }
  }

  void _afterSettling({required bool lookAtLock, bool lookAtScreens = false}) {
    if (!_begun) return;
    _settling?.cancel();
    // Kept until looked at, should an unlock put off the look a wake
    // asked for.
    if (lookAtScreens) _screensUnseen = true;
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
      if (_screensUnseen) {
        _screensUnseen = false;
        _steadying?.cancel();
        await _lookAtScreens();
      } else {
        await _startForScreens();
      }
    });
  }

  /// Notes the screens connected now, and starts the scenes of those
  /// that were not when Watson last looked, the time before included.
  Future<void> _lookAtScreens() async {
    // Asleep, dark or settling, a monitor may be gone only for now:
    // looked at once that is over. Asked again after the answer, which
    // may have come after the displays went off.
    if (_cannotLook) {
      _screensUnseen = true;
      return;
    }
    final List<Screen> screens;
    try {
      screens = await desktop.screens();
    } on Exception {
      // Tried again at the unlock or the next change. While locked, a
      // screen connected now counts from now at the latest; otherwise
      // the next look is timed afresh.
      _screensUnseen = true;
      _changedUnseen = _locked ? _changedUnseen ?? _now() : null;
      return;
    }
    if (_cannotLook) {
      _screensUnseen = true;
      return;
    }
    final at = _changedUnseen ?? _now();
    _changedUnseen = null;
    final now = {
      for (final screen in screens)
        if (!screen.builtIn) screen.id,
    };
    final before = record.screens;
    _present = now;
    if (before == null || !_sameSet(before, now)) {
      // Written before any scene starts, so nothing runs it twice.
      record.screens = now;
      record.save();
    }
    if (before == null || !_on) return;
    final came = now.difference(before);
    for (final start in _screenStarts) {
      if (came.contains(start.screen)) {
        _came[_keyOf(start)] = at;
      }
    }
    _came.removeWhere((key, _) => !now.contains(key.screen));
    await _startForScreens();
  }

  bool get _cannotLook => _asleep || _dark || _unsettled;

  static bool _sameSet(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);

  /// Starts the scenes of the screens that came, once the user is there
  /// to see them; a screen that came more than [grace] ago, or has gone
  /// again, starts nothing.
  Future<void> _startForScreens() async {
    if (_came.isEmpty || !_mayStart) return;
    final now = _now();
    final came = Map.of(_came);
    _came.clear();
    final due = <(ScreenStart, Scene, DateTime)>[];
    for (final start in _screenStarts) {
      final at = came[_keyOf(start)];
      if (at == null || !_present.contains(start.screen)) continue;
      if (now.difference(at) > grace) continue;
      final scene = _sceneOf(start.scene);
      if (scene == null || _busy(scene)) continue;
      due.add((start, scene, at));
    }
    for (final (i, (start, scene, at)) in due.indexed) {
      // A scene before this one may have taken a while to start, and
      // the switch, the lock or the screen changed meanwhile.
      if (!_mayStart) {
        // Kept for the unlock, unless the switch went off.
        if (_on) {
          for (final (start, _, at) in due.skip(i)) {
            _came.putIfAbsent(_keyOf(start), () => at);
          }
        }
        return;
      }
      if (!_present.contains(start.screen)) continue;
      if (_now().difference(at) > grace || _busy(scene)) continue;
      final SceneRun run;
      try {
        run = await _start(scene);
      } on Exception {
        continue;
      }
      final late = _now().difference(at) >= const Duration(minutes: 1);
      await _tell(
        scene,
        late
            ? '${start.name} was connected at ${_clock(at)}, started late '
                  'at ${_clock(_now())}'
            : '${start.name} was connected',
        run,
      );
    }
  }

  static ({String scene, String screen}) _keyOf(ScreenStart start) =>
      (scene: start.scene.toLowerCase(), screen: start.screen);

  Scene? _sceneOf(String name) {
    for (final scene in _scenes) {
      if (scene.name.toLowerCase() == name.toLowerCase()) return scene;
    }
    return null;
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
      final now = _now();
      final late = now.difference(at) >= const Duration(minutes: 1);
      await _tell(
        scene,
        late
            ? 'Due at ${start.at}, started late at ${_clock(now)}'
            : start.words,
        run,
      );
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

  /// Says that [scene] started, [why], and what of it did not open.
  Future<void> _tell(Scene scene, String why, SceneRun run) async {
    final failed = run.of - run.opened;
    final body = [
      why,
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
