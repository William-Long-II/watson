import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/scenes/scene.dart';
import 'package:watson/scenes/scene_start.dart';
import 'package:watson/scenes/scene_starter.dart';

import '../support/fakes.dart';

const _scene = Scene(name: 'Work', steps: ['Mail', 'Calendar']);
const _start = SceneStart(scene: 'Work', hour: 9, minute: 0);
const _settle = Duration(seconds: 10);

/// A Monday, an hour before the scene is due.
final _monday8 = DateTime(2026, 12, 28, 8);

/// One run of Watson, on a fake clock: [skip] moves the wall clock on
/// without any timer seeing it, as sleep and changing the clock do.
class _Watson {
  _Watson(
    this.async, {
    required this.record,
    DateTime? from,
    this.on = true,
    List<SceneStart> starts = const [_start],
    LocalTime? local,
  }) : _from = from ?? _monday8 {
    _began = async.elapsed;
    starter = SceneStarter(
      record: record,
      desktop: desktop,
      now: now,
      start: (scene) async {
        // What was recorded by the time the scene starts.
        recordedFirst.add(record.entry(scene.name)?.due);
        ran.add(now());
        return result;
      },
      busy: (scene) => busy,
      settle: _settle,
      local: local,
    )..update(scenes: const [_scene], starts: starts, on: on);
  }

  final FakeAsync async;
  final StartRecord record;
  final DateTime _from;
  late final Duration _began;
  final bool on;
  late final SceneStarter starter;
  final desktop = FakeDesktop();
  var skipped = Duration.zero;
  final ran = <DateTime>[];
  final recordedFirst = <String?>[];
  SceneRun result = (opened: 2, of: 2);
  var busy = false;

  DateTime now() => _from.add(async.elapsed - _began + skipped);

  void begin() {
    starter.begin();
    async.flushMicrotasks();
  }

  void emit(BarWindowEvent event) {
    starter.onEvent(event);
    async.flushMicrotasks();
  }

  /// Sleeps for [long], waking to the settle.
  void sleep(Duration long) {
    emit(const ComputerSleeping());
    skipped += long;
    emit(const ComputerWoke());
    async.elapse(_settle);
  }

  /// Runs the clock on until [time] on the day of [_from].
  void until(int hour, [int minute = 0]) {
    final at = DateTime(_from.year, _from.month, _from.day, hour, minute);
    async.elapse(at.difference(now()));
  }

  List<String> get told => [for (final shown in desktop.shown) shown.body];
}

void main() {
  test('a scene starts at its time on a chosen day, and says so', () {
    fakeAsync((async) {
      final watson = _Watson(async, record: StartRecord())..begin();
      watson.until(8, 59);
      expect(watson.ran, isEmpty);

      watson.until(9);
      expect(watson.ran, [DateTime(2026, 12, 28, 9)]);
      final shown = watson.desktop.shown.single;
      expect(shown.title, 'Watson started “Work”');
      expect(shown.body, 'At 09:00, Monday to Friday.');
      expect(shown.tag, 'Work');

      // Once that day, and again the next.
      watson.until(23);
      expect(watson.ran, hasLength(1));
      async.elapse(const Duration(hours: 10));
      expect(watson.ran.last, DateTime(2026, 12, 29, 9));
      watson.starter.dispose();
    });
  });

  test('not on a day that is not chosen', () {
    fakeAsync((async) {
      final watson = _Watson(
        async,
        record: StartRecord(),
        starts: const [
          SceneStart(scene: 'Work', hour: 9, minute: 0, days: {6, 7}),
        ],
      )..begin();
      watson.until(23);
      expect(watson.ran, isEmpty);
      watson.starter.dispose();
    });
  });

  test('nothing starts, and no timer is set, until it is turned on', () {
    fakeAsync((async) {
      final watson = _Watson(async, record: StartRecord(), on: false)..begin();
      async.elapse(_settle);
      expect(watson.starter.waiting, isFalse);
      watson.until(10);
      expect(watson.ran, isEmpty);
    });
  });

  test('no timer is set without a time', () {
    fakeAsync((async) {
      final watson = _Watson(async, record: StartRecord(), starts: const [])
        ..begin();
      async.elapse(_settle);
      expect(watson.starter.waiting, isFalse);
    });
  });

  test('the timer waits fifteen minutes at most, for a clock that jumps', () {
    fakeAsync((async) {
      final watson = _Watson(async, record: StartRecord())..begin();
      async.elapse(_settle);
      // The wall clock goes on to 08:55 with no timer seeing it.
      watson.skipped = const Duration(minutes: 55);
      async.elapse(const Duration(minutes: 14));
      expect(watson.ran, isEmpty);

      async.elapse(const Duration(minutes: 1));
      expect(watson.ran, hasLength(1));
      watson.starter.dispose();
    });
  });

  test('a changed clock is looked at at once', () {
    fakeAsync((async) {
      final watson = _Watson(async, record: StartRecord())..begin();
      async.elapse(_settle);
      watson.skipped = const Duration(hours: 1, minutes: 5);
      watson.emit(const ClockChanged());
      expect(watson.ran, hasLength(1));
      expect(watson.told.single, 'Due at 09:00, started late at 09:05.');
      watson.starter.dispose();
    });
  });

  test('a time set after it came does not start the scene that day', () {
    fakeAsync((async) {
      final watson = _Watson(
        async,
        record: StartRecord(),
        from: DateTime(2026, 12, 28, 9, 10),
      )..begin();
      async.elapse(const Duration(hours: 1));
      expect(watson.ran, isEmpty);
      async.elapse(const Duration(hours: 23));
      expect(watson.ran.single, DateTime(2026, 12, 29, 9));
      watson.starter.dispose();
    });
  });

  test('times before it was turned on do not count', () {
    fakeAsync((async) {
      final record = StartRecord();
      final watson = _Watson(async, record: record, on: false)..begin();
      watson.until(9, 5);
      watson.starter.update(
        scenes: const [_scene],
        starts: const [_start],
        on: true,
      );
      async.elapse(const Duration(minutes: 30));
      expect(watson.ran, isEmpty);
      watson.starter.dispose();
    });
  });

  group('asleep at the time', () {
    test('it starts on waking within half an hour, and says it is late', () {
      fakeAsync((async) {
        final watson = _Watson(async, record: StartRecord())..begin();
        watson.until(8, 50);
        watson.sleep(const Duration(minutes: 39));
        expect(watson.ran.single, DateTime(2026, 12, 28, 9, 29, 10));
        expect(watson.told.single, 'Due at 09:00, started late at 09:29.');
        watson.starter.dispose();
      });
    });

    test('later than that, it is missed and said so in Settings', () {
      fakeAsync((async) {
        final record = StartRecord();
        final watson = _Watson(async, record: record)..begin();
        watson.until(8, 50);
        watson.sleep(const Duration(minutes: 41));
        expect(watson.ran, isEmpty);
        expect(record.entry('Work')!.missedWords, 'Monday 09:00');

        watson.until(23);
        expect(watson.ran, isEmpty);
        // The next day's runs, and the missed one is no longer said.
        async.elapse(const Duration(hours: 10));
        expect(watson.ran, hasLength(1));
        expect(record.entry('Work')!.missedWords, isNull);
        watson.starter.dispose();
      });
    });

    test('a week of missed times gives one run at most', () {
      fakeAsync((async) {
        final watson = _Watson(
          async,
          record: StartRecord(),
          starts: const [
            SceneStart(
              scene: 'Work',
              hour: 9,
              minute: 0,
              days: {1, 2, 3, 4, 5, 6, 7},
            ),
          ],
        )..begin();
        watson.until(8);
        async.elapse(_settle);
        watson.sleep(const Duration(days: 6, hours: 1, minutes: 5));
        expect(watson.ran, hasLength(1));
        watson.starter.dispose();
      });
    });
  });

  group('locked at the time', () {
    test('it waits for the unlock, then starts within half an hour', () {
      fakeAsync((async) {
        final watson = _Watson(async, record: StartRecord())..begin();
        watson.until(8, 55);
        watson.emit(const ScreenLocked());
        watson.until(9, 20);
        expect(watson.ran, isEmpty);

        watson.emit(const ScreenUnlocked());
        async.elapse(_settle);
        expect(watson.ran.single, DateTime(2026, 12, 28, 9, 20, 10));
        expect(watson.told.single, 'Due at 09:00, started late at 09:20.');
        watson.starter.dispose();
      });
    });

    test('unlocked later than that, it is missed', () {
      fakeAsync((async) {
        final record = StartRecord();
        final watson = _Watson(async, record: record)..begin();
        watson.until(8, 55);
        watson.emit(const ScreenLocked());
        watson.until(9, 40);
        watson.emit(const ScreenUnlocked());
        async.elapse(_settle);
        expect(watson.ran, isEmpty);
        expect(record.entry('Work')!.missedWords, 'Monday 09:00');
        watson.starter.dispose();
      });
    });

    test('a screen locked when Watson starts is waited for too', () {
      fakeAsync((async) {
        final watson = _Watson(async, record: StartRecord());
        watson.desktop.locked = true;
        watson.begin();
        watson.until(9, 10);
        expect(watson.ran, isEmpty);

        watson.emit(const ScreenUnlocked());
        async.elapse(_settle);
        expect(watson.ran, hasLength(1));
        watson.starter.dispose();
      });
    });

    test('after a sleep, the lock is asked again', () {
      fakeAsync((async) {
        final watson = _Watson(async, record: StartRecord())..begin();
        watson.until(8, 50);
        // Locked as it slept, with nobody told.
        watson.desktop.locked = true;
        watson.sleep(const Duration(minutes: 20));
        expect(watson.ran, isEmpty);

        watson.desktop.locked = false;
        watson.emit(const ScreenUnlocked());
        async.elapse(_settle);
        expect(watson.ran, hasLength(1));
        watson.starter.dispose();
      });
    });
  });

  group('Watson closed at the time', () {
    test('it starts when Watson does, within half an hour', () {
      fakeAsync((async) {
        final record = StartRecord();
        final first = _Watson(async, record: record)..begin();
        first.until(8, 30);
        first.starter.dispose();

        final second = _Watson(
          async,
          record: record,
          from: DateTime(2026, 12, 28, 9, 20),
        )..begin();
        async.elapse(_settle);
        expect(second.ran.single, DateTime(2026, 12, 28, 9, 20, 10));
        second.starter.dispose();
      });
    });

    test('later than that, it is missed', () {
      fakeAsync((async) {
        final record = StartRecord();
        _Watson(async, record: record)
          ..begin()
          ..starter.dispose();
        final second = _Watson(
          async,
          record: record,
          from: DateTime(2026, 12, 28, 9, 45),
        )..begin();
        async.elapse(_settle);
        expect(second.ran, isEmpty);
        expect(record.entry('Work')!.missedWords, 'Monday 09:00');
        second.starter.dispose();
      });
    });
  });

  group('never twice', () {
    test('the time is recorded before the scene starts', () {
      fakeAsync((async) {
        final record = StartRecord();
        final watson = _Watson(async, record: record)..begin();
        watson.until(9);
        expect(watson.recordedFirst, ['2026-12-28 09:00']);
        watson.starter.dispose();

        // Watson started again at once: the time is not run again.
        final again = _Watson(
          async,
          record: record,
          from: DateTime(2026, 12, 28, 9, 1),
        )..begin();
        async.elapse(_settle);
        expect(again.ran, isEmpty);
        again.starter.dispose();
      });
    });

    test('nor while the scene is starting, or started a moment ago', () {
      fakeAsync((async) {
        final watson = _Watson(async, record: StartRecord())..begin();
        watson.busy = true;
        watson.until(9);
        expect(watson.ran, isEmpty);
        expect(watson.desktop.shown, isEmpty);

        // Nor once it is done, that day.
        watson.busy = false;
        watson.until(12);
        expect(watson.ran, isEmpty);
        watson.starter.dispose();
      });
    });

    test('nor when the clocks go back and the time comes round again', () {
      fakeAsync((async) {
        final watson = _Watson(
          async,
          record: StartRecord(),
          from: DateTime(2027, 10, 31, 0, 30),
          starts: const [
            SceneStart(scene: 'Work', hour: 1, minute: 30, days: {7}),
          ],
        )..begin();
        watson.until(1, 45);
        expect(watson.ran, hasLength(1));
        // At 02:00 the clocks go back to 01:00.
        watson.until(2);
        watson.skipped -= const Duration(hours: 1);
        watson.emit(const ClockChanged());
        watson.until(2, 30);
        expect(watson.ran, hasLength(1));
        watson.starter.dispose();
      });
    });
  });

  test('lines that did not open are counted in the notification', () {
    fakeAsync((async) {
      final watson = _Watson(async, record: StartRecord())..begin();
      watson.result = (opened: 3, of: 5);
      watson.until(9);
      expect(
        watson.told.single,
        'At 09:00, Monday to Friday. 2 of 5 things didn\'t open.',
      );
      watson.starter.dispose();
    });
  });

  test('a start changed is a new one, whose earlier times do not count', () {
    fakeAsync((async) {
      final watson = _Watson(async, record: StartRecord())..begin();
      watson.until(8, 10);
      watson.starter.update(
        scenes: const [_scene],
        starts: const [SceneStart(scene: 'Work', hour: 8, minute: 0)],
        on: true,
      );
      watson.until(12);
      expect(watson.ran, isEmpty);
      watson.starter.dispose();
    });
  });

  test('the record is kept in a file from one run to the next', () {
    final folder = Directory.systemTemp.createTempSync('watson-starts');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/scene-starts.json');
    fakeAsync((async) {
      final watson = _Watson(async, record: StartRecord(file: file))..begin();
      watson.until(9);
      watson.starter.dispose();
    });
    final read = StartRecord(file: file);
    expect(read.onSince, _monday8);
    expect(read.entry('Work')!.due, '2026-12-28 09:00');
    expect(read.entry('work')!.setting, _start.setting);

    // A file that cannot be read is begun afresh.
    file.writeAsStringSync('{not json');
    expect(StartRecord(file: file).entry('Work'), isNull);
  });
}
