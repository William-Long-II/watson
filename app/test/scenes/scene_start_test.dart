import 'package:flutter_test/flutter_test.dart';
import 'package:watson/scenes/scene_start.dart';
import 'package:watson/state/settings.dart';

// 28 December 2026 is a Monday.
const _work = SceneStart(scene: 'Work', hour: 9, minute: 0);

/// The local time where the clocks go forward from 01:00 to 02:00 on
/// 28 March 2027, as Dart gives a time in the gap: an hour on.
DateTime _springForward(int year, int month, int day, int hour, int minute) =>
    year == 2027 && month == 3 && day == 28 && hour == 1
    ? DateTime(year, month, day, 2, minute)
    : DateTime(year, month, day, hour, minute);

void main() {
  group('a time typed', () {
    test('is read as hours and minutes', () {
      expect(SceneStart.parseTime('9:00'), (hour: 9, minute: 0));
      expect(SceneStart.parseTime(' 09:05 '), (hour: 9, minute: 5));
      expect(SceneStart.parseTime('21.30'), (hour: 21, minute: 30));
    });

    test('that is no time is refused', () {
      for (final text in ['', 'nine', '24:00', '9:60', '9', '9:5', '109:00']) {
        expect(SceneStart.parseTime(text), isNull, reason: text);
      }
    });
  });

  test('its days are put in words', () {
    SceneStart on(Set<int> days) =>
        SceneStart(scene: 'X', hour: 9, minute: 0, days: days);
    expect(on({1, 2, 3, 4, 5}).dayWords, 'Monday to Friday');
    expect(on({1, 2, 3, 4, 5, 6, 7}).dayWords, 'every day');
    expect(on({7, 6}).dayWords, 'weekends');
    expect(on({3}).dayWords, 'Wednesdays');
    expect(on({5, 1, 3}).dayWords, 'Mon, Wed, Fri');
    expect(_work.words, 'At 09:00, Monday to Friday');
  });

  group('the next time it is due', () {
    test('is later today when the time has not come', () {
      expect(
        _work.nextDue(DateTime(2026, 12, 28, 8)),
        DateTime(2026, 12, 28, 9),
      );
    });

    test('is the next day chosen once it has', () {
      expect(
        _work.nextDue(DateTime(2026, 12, 28, 9)),
        DateTime(2026, 12, 29, 9),
      );
      // Friday evening: Monday, past the weekend.
      expect(_work.nextDue(DateTime(2027, 1, 1, 18)), DateTime(2027, 1, 4, 9));
    });

    test('is past midnight for a time after it', () {
      const late = SceneStart(scene: 'Night', hour: 0, minute: 15, days: {2});
      expect(
        late.nextDue(DateTime(2026, 12, 28, 23, 50)),
        DateTime(2026, 12, 29, 0, 15),
      );
    });
  });

  group('the last time it was due', () {
    test('is today once the time has come, with its date', () {
      final last = _work.lastDue(DateTime(2026, 12, 28, 9, 10))!;
      expect(last.due, DateTime(2026, 12, 28, 9));
      expect(_work.dueId(last.date), '2026-12-28 09:00');
    });

    test('is the last day chosen before it, over the weekend', () {
      final last = _work.lastDue(DateTime(2027, 1, 3, 12))!;
      expect(last.due, DateTime(2027, 1, 1, 9));
    });
  });

  test('a time the clocks skip is due at the first minute after them', () {
    const early = SceneStart(scene: 'Early', hour: 1, minute: 30, days: {7});
    expect(
      early.dueOn(DateTime.utc(2027, 3, 28), local: _springForward),
      DateTime(2027, 3, 28, 2),
    );
    // Other days keep their time.
    expect(
      early.dueOn(DateTime.utc(2027, 4, 4), local: _springForward),
      DateTime(2027, 4, 4, 1, 30),
    );
  });

  group('in the settings file', () {
    test('a start is written and read back', () {
      const start = SceneStart(
        scene: 'Work',
        hour: 7,
        minute: 45,
        days: {6, 1},
      );
      expect(start.toJson(), {
        'scene': 'Work',
        'at': '07:45',
        'days': [1, 6],
      });
      expect(SceneStart.fromJson(start.toJson()), start);
    });

    test('one that cannot be used is refused', () {
      for (final json in <Object?>[
        null,
        'Work 9:00',
        {'scene': 'Work', 'at': '9:00'},
        {
          'scene': '',
          'at': '9:00',
          'days': [1],
        },
        {
          'scene': 'Work',
          'at': '25:00',
          'days': [1],
        },
        {'scene': 'Work', 'at': '9:00', 'days': <int>[]},
        {
          'scene': 'Work',
          'at': '9:00',
          'days': [0, 8, 'Monday'],
        },
      ]) {
        expect(SceneStart.fromJson(json), isNull, reason: '$json');
      }
    });

    test('each scene keeps only its first start', () {
      final read = Settings.fromJson({
        'sceneStarts': [
          {
            'scene': 'Work',
            'at': '09:00',
            'days': [1],
          },
          {
            'scene': 'work',
            'at': '10:00',
            'days': [2],
          },
          {
            'scene': 'Gym',
            'at': '18:00',
            'days': [3],
          },
        ],
      });
      expect(
        [for (final start in read.sceneStarts) start.at],
        ['09:00', '18:00'],
      );
    });

    test('scenes start by themselves only once turned on', () {
      expect(const Settings().sceneStartsOn, isFalse);
      expect(Settings.fromJson({}).sceneStartsOn, isFalse);
      expect(Settings.fromJson({'sceneStartsOn': true}).sceneStartsOn, isTrue);
    });
  });
}
