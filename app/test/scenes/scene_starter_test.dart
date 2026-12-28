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
    this.scenes = const [_scene],
    this.takes = Duration.zero,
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
        names.add(scene.name);
        // Placing windows can take a while.
        if (takes > Duration.zero) await Future<void>.delayed(takes);
        return result;
      },
      busy: (scene) => busy,
      settle: _settle,
      local: local,
    )..update(scenes: scenes, starts: starts, on: on);
  }

  final List<Scene> scenes;
  final Duration takes;
  final names = <String>[];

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
  void until(int hour, [int minute = 0, int second = 0]) {
    final at = DateTime(
      _from.year,
      _from.month,
      _from.day,
      hour,
      minute,
      second,
    );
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

  group('just after waking or unlocking', () {
    test('a changed clock starts nothing before the lock is asked', () {
      fakeAsync((async) {
        final watson = _Watson(async, record: StartRecord())..begin();
        watson.until(8, 50);
        watson.emit(const ComputerSleeping());
        watson.skipped += const Duration(minutes: 20);
        // Locked as it slept, with nobody told.
        watson.desktop.locked = true;
        watson.emit(const ComputerWoke());
        watson.emit(const ClockChanged());
        async.elapse(const Duration(minutes: 1));
        expect(watson.ran, isEmpty);
        watson.starter.dispose();
      });
    });

    test('nor does a timer that comes due then', () {
      fakeAsync((async) {
        final watson = _Watson(async, record: StartRecord())..begin();
        watson.until(8, 59, 55);
        watson.emit(const ComputerSleeping());
        watson.skipped += const Duration(minutes: 5);
        watson.desktop.locked = true;
        watson.emit(const ComputerWoke());
        async.elapse(const Duration(minutes: 1));
        expect(watson.ran, isEmpty);
        watson.starter.dispose();
      });
    });

    test('after an unlock, the timer waits for the settle too', () {
      fakeAsync((async) {
        final watson = _Watson(async, record: StartRecord())..begin();
        watson.until(8, 50);
        watson.emit(const ScreenLocked());
        watson.until(9, 14, 55);
        watson.emit(const ScreenUnlocked());
        async.elapse(const Duration(seconds: 6));
        expect(watson.ran, isEmpty);
        async.elapse(_settle);
        expect(watson.ran.single, DateTime(2026, 12, 28, 9, 15, 5));
        watson.starter.dispose();
      });
    });
  });

  group('two scenes due together', () {
    const scenes = [
      Scene(name: 'Mail', steps: ['Mail']),
      Scene(name: 'Chat', steps: ['Chat']),
    ];
    const starts = [
      SceneStart(scene: 'Mail', hour: 9, minute: 0),
      SceneStart(scene: 'Chat', hour: 9, minute: 0),
    ];

    _Watson two(FakeAsync async, StartRecord record, {DateTime? from}) =>
        _Watson(
          async,
          record: record,
          from: from,
          scenes: scenes,
          starts: starts,
          takes: const Duration(seconds: 15),
        )..begin();

    test('the second does not start once the switch is off', () {
      fakeAsync((async) {
        final watson = two(async, StartRecord());
        watson.until(9);
        async.elapse(const Duration(seconds: 5));
        watson.starter.update(scenes: scenes, starts: starts, on: false);
        async.elapse(const Duration(minutes: 1));
        expect(watson.names, ['Mail']);
        watson.starter.dispose();
      });
    });

    test('nor once the screen is locked, and starts after the unlock', () {
      fakeAsync((async) {
        final watson = two(async, StartRecord());
        watson.until(9);
        async.elapse(const Duration(seconds: 5));
        watson.emit(const ScreenLocked());
        async.elapse(const Duration(minutes: 1));
        expect(watson.names, ['Mail']);

        watson.emit(const ScreenUnlocked());
        async.elapse(const Duration(minutes: 1));
        expect(watson.names, ['Mail', 'Chat']);
        watson.starter.dispose();
      });
    });

    test('the second is recorded only as it starts', () {
      fakeAsync((async) {
        final record = StartRecord();
        final watson = two(async, record);
        watson.until(9);
        expect(watson.names, ['Mail']);
        expect(record.entry('Chat')!.due, isNull);
        // Watson quits while the first is starting.
        watson.starter.dispose();

        final again = two(async, record, from: DateTime(2026, 12, 28, 9, 1));
        async.elapse(_settle);
        expect(again.names, ['Chat']);
        again.starter.dispose();
      });
    });
  });

  group('a clock put back', () {
    // Every day, so the day before has a time too.
    const daily = [
      SceneStart(
        scene: 'Work',
        hour: 9,
        minute: 0,
        days: {1, 2, 3, 4, 5, 6, 7},
      ),
    ];

    /// Started on the Thursday before, so the days before Monday's time
    /// are armed too; left at Monday 09:20, after five runs.
    _Watson ranMonday(FakeAsync async, StartRecord record) {
      final watson = _Watson(
        async,
        record: record,
        from: DateTime(2026, 12, 24, 8),
        starts: daily,
      )..begin();
      async.elapse(const Duration(days: 4, hours: 1, minutes: 20));
      expect(watson.ran.last, DateTime(2026, 12, 28, 9));
      expect(watson.ran, hasLength(5));
      return watson;
    }

    for (final (back, words) in [
      (const Duration(hours: 2), 'two hours'),
      (const Duration(days: 1), 'a day'),
    ]) {
      test('$words and right again runs nothing twice, nor shows missed', () {
        fakeAsync((async) {
          final record = StartRecord();
          final watson = ranMonday(async, record);

          watson.skipped -= back;
          watson.emit(const ClockChanged());
          async.elapse(const Duration(minutes: 1));
          watson.skipped += back;
          watson.emit(const ClockChanged());
          async.elapse(const Duration(minutes: 1));
          expect(watson.ran, hasLength(5));
          expect(record.entry('Work')!.missedWords, isNull);
          expect(record.entry('Work')!.due, '2026-12-28 09:00');
          watson.starter.dispose();
        });
      });
    }

    test('nor after Watson starts again', () {
      fakeAsync((async) {
        final record = StartRecord();
        ranMonday(async, record).starter.dispose();
        // Started again with the clock a day behind.
        final again = _Watson(
          async,
          record: record,
          from: DateTime(2026, 12, 27, 9, 20),
          starts: daily,
        )..begin();
        async.elapse(const Duration(hours: 1));
        expect(again.ran, isEmpty);
        expect(record.entry('Work')!.missedWords, isNull);
        again.starter.dispose();
      });
    });

    test('from far ahead does not hold the starts back till then', () {
      fakeAsync((async) {
        final watson = _Watson(async, record: StartRecord(), starts: daily)
          ..begin();
        // The clock is a week ahead for a while, then put right.
        watson.skipped += const Duration(days: 7);
        watson.emit(const ClockChanged());
        async.elapse(const Duration(minutes: 65));
        expect(watson.ran.single, DateTime(2027, 1, 4, 9));
        watson.skipped -= const Duration(days: 7);
        watson.emit(const ClockChanged());
        async.elapse(const Duration(days: 1));
        expect(watson.ran.last, DateTime(2026, 12, 29, 9));
        watson.starter.dispose();
      });
    });
  });

  test('nothing starts while the computer sleeps', () {
    fakeAsync((async) {
      final watson = _Watson(async, record: StartRecord())..begin();
      watson.until(8, 59);
      // Timers can still fire while the computer sleeps.
      watson.emit(const ComputerSleeping());
      watson.until(9, 1);
      expect(watson.ran, isEmpty);

      watson.emit(const ComputerWoke());
      async.elapse(_settle);
      expect(watson.ran.single, DateTime(2026, 12, 28, 9, 1, 10));
      watson.starter.dispose();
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

    // Written beside and renamed, so nothing is left beside it.
    expect(folder.listSync().map((e) => e.uri.pathSegments.last), [
      'scene-starts.json',
    ]);

    // A file that cannot be read is begun afresh.
    file.writeAsStringSync('{not json');
    expect(StartRecord(file: file).entry('Work'), isNull);
  });
}
