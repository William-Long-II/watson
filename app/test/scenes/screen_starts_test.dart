import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/scenes/scene.dart';
import 'package:watson/scenes/scene_start.dart';
import 'package:watson/scenes/scene_starter.dart';
import 'package:watson/state/settings.dart';

import '../support/fakes.dart';

const _scene = Scene(name: 'Desk', steps: ['Mail', 'Calendar']);
const _dell = Screen(id: 'DEL:41A2:12345', name: 'DELL U2723QE');
const _lg = Screen(id: 'GSM:5B7F:6789', name: 'LG HDR 4K');
const _laptop = Screen(id: 'BOE:0A1B', name: 'Built-in', builtIn: true);
const _start = ScreenStart(
  scene: 'Desk',
  screen: 'DEL:41A2:12345',
  name: 'DELL U2723QE',
);
const _settle = Duration(seconds: 10);
const _steady = Duration(seconds: 5);

/// One run of Watson on a fake clock, with the screens of [desktop].
class _Watson {
  _Watson(
    this.async, {
    StartRecord? record,
    List<Screen> connected = const [],
    this.on = true,
  }) : record = record ?? StartRecord() {
    desktop.connected = [...connected];
    starter =
        SceneStarter(
          record: this.record,
          desktop: desktop,
          now: now,
          start: (scene) async {
            // What was noted by the time the scene starts.
            notedFirst.add(this.record.screens);
            ran.add(now());
            return (opened: 2, of: 2);
          },
          busy: (scene) => busy,
          settle: _settle,
          steady: _steady,
        )..update(
          scenes: const [_scene],
          starts: const [],
          screens: const [_start],
          on: on,
        );
  }

  final FakeAsync async;
  final StartRecord record;
  final bool on;
  late final SceneStarter starter;
  final desktop = FakeDesktop();
  final ran = <DateTime>[];
  final notedFirst = <Set<String>?>[];
  var busy = false;
  var skipped = Duration.zero;

  DateTime now() => DateTime(2026, 12, 28, 8).add(async.elapsed + skipped);

  /// Watson starts, and looks at the screens once things settle.
  void begin() {
    starter.begin();
    async.elapse(_settle);
  }

  void emit(BarWindowEvent event) {
    // As the system answers when asked.
    if (event is ScreenLocked) desktop.locked = true;
    if (event is ScreenUnlocked) desktop.locked = false;
    starter.onEvent(event);
    async.flushMicrotasks();
  }

  /// The screens become [screens], and the system says so.
  void connect(List<Screen> screens) {
    desktop.connected = [...screens];
    emit(const ScreensChanged());
  }

  List<String> get told => [for (final shown in desktop.shown) shown.body];
}

void main() {
  test('a scene starts once its screen has stayed connected a moment', () {
    fakeAsync((async) {
      final watson = _Watson(async, connected: const [_laptop])..begin();
      watson.connect(const [_laptop, _dell]);
      async.elapse(const Duration(seconds: 4));
      expect(watson.ran, isEmpty);

      async.elapse(const Duration(seconds: 1));
      expect(watson.ran, hasLength(1));
      final shown = watson.desktop.shown.single;
      expect(shown.title, 'Watson started “Desk”');
      expect(shown.body, 'DELL U2723QE was connected.');
      expect(shown.tag, 'Desk');
      // Noted before the scene started, so a restart then runs nothing.
      expect(watson.notedFirst.single, {'DEL:41A2:12345'});

      // Another screen coming does not start it again.
      watson.connect(const [_laptop, _dell, _lg]);
      async.elapse(_steady);
      expect(watson.ran, hasLength(1));
      watson.starter.dispose();
    });
  });

  test('a screen that comes and goes in a moment starts nothing', () {
    fakeAsync((async) {
      final watson = _Watson(async)..begin();
      watson.connect(const [_dell]);
      async.elapse(const Duration(seconds: 2));
      watson.connect(const []);
      async.elapse(const Duration(seconds: 10));
      expect(watson.ran, isEmpty);
      watson.starter.dispose();
    });
  });

  test('nor one that blinks off and on, as a dock does', () {
    fakeAsync((async) {
      final watson = _Watson(async, connected: const [_dell])..begin();
      watson.connect(const []);
      async.elapse(const Duration(seconds: 2));
      watson.connect(const [_dell]);
      async.elapse(const Duration(seconds: 10));
      expect(watson.ran, isEmpty);
      watson.starter.dispose();
    });
  });

  test('nor one there before the computer slept and after it woke', () {
    fakeAsync((async) {
      final watson = _Watson(async, connected: const [_dell])..begin();
      watson.emit(const ComputerSleeping());
      // Gone dark as it slept, told before the computer stopped.
      watson.connect(const []);
      watson.desktop.connected = const [_dell];
      watson.emit(const ComputerWoke());
      async.elapse(_settle + _steady);
      expect(watson.ran, isEmpty);
      watson.starter.dispose();
    });
  });

  test('nor one that drops off as the displays turn off, and comes back', () {
    fakeAsync((async) {
      final watson = _Watson(async, connected: const [_dell])..begin();
      watson.emit(const ScreensAsleep());
      watson.connect(const []);
      async.elapse(const Duration(hours: 2));
      watson.desktop.connected = const [_dell];
      watson.emit(const ScreensChanged());
      watson.emit(const ScreensAwake());
      async.elapse(_settle + _steady);
      expect(watson.ran, isEmpty);

      watson.starter.dispose();
    });
  });

  test('one plugged in while the displays were off counts once on', () {
    fakeAsync((async) {
      final watson = _Watson(async)..begin();
      watson.emit(const ScreensAsleep());
      watson.connect(const [_dell]);
      async.elapse(const Duration(minutes: 5));
      expect(watson.ran, isEmpty);
      watson.emit(const ScreensAwake());
      async.elapse(_settle);
      expect(watson.ran, hasLength(1));
      watson.starter.dispose();
    });
  });

  test('one plugged in while the computer slept starts it on waking', () {
    fakeAsync((async) {
      final watson = _Watson(async)..begin();
      watson.emit(const ComputerSleeping());
      watson.skipped = const Duration(hours: 1);
      watson.desktop.connected = const [_dell];
      watson.emit(const ComputerWoke());
      async.elapse(const Duration(seconds: 9));
      expect(watson.ran, isEmpty);
      async.elapse(const Duration(seconds: 1));
      expect(watson.ran, hasLength(1));
      expect(watson.told.single, 'DELL U2723QE was connected.');
      watson.starter.dispose();
    });
  });

  test('nor one that comes back slowly after waking', () {
    fakeAsync((async) {
      final watson = _Watson(async, connected: const [_lg, _dell])..begin();
      watson.emit(const ComputerSleeping());
      watson.desktop.connected = const [];
      async.elapse(const Duration(seconds: 5));
      watson.emit(const ComputerWoke());
      async.elapse(const Duration(seconds: 1));
      watson.connect(const [_lg]);
      async.elapse(const Duration(seconds: 7));
      watson.connect(const [_lg, _dell]);
      async.elapse(const Duration(minutes: 2));
      expect(watson.ran, isEmpty);
      watson.starter.dispose();
    });
  });

  test('nor one gone while the computer woke by itself, displays off', () {
    fakeAsync((async) {
      final watson = _Watson(async, connected: const [_dell])..begin();
      watson.emit(const ScreensAsleep());
      watson.connect(const []);
      watson.emit(const ComputerSleeping());
      async.elapse(const Duration(minutes: 1));
      // Windows wakes the computer for upkeep and leaves the displays off.
      watson.emit(const ComputerWoke());
      async.elapse(const Duration(minutes: 5));
      watson.emit(const ScreensAwake());
      async.elapse(const Duration(seconds: 2));
      watson.connect(const [_dell]);
      async.elapse(const Duration(minutes: 2));
      expect(watson.ran, isEmpty);
      watson.starter.dispose();
    });
  });

  test('nor one gone when the displays go off again just after coming on', () {
    fakeAsync((async) {
      final watson = _Watson(async, connected: const [_dell])..begin();
      watson.emit(const ScreensAsleep());
      watson.connect(const []);
      async.elapse(const Duration(minutes: 1));
      watson.emit(const ScreensAwake());
      watson.connect(const [_dell]);
      async.elapse(const Duration(seconds: 5));
      watson.emit(const ScreensAsleep());
      watson.connect(const []);
      async.elapse(const Duration(minutes: 10));
      watson.emit(const ScreensAwake());
      async.elapse(const Duration(seconds: 2));
      watson.connect(const [_dell]);
      async.elapse(const Duration(minutes: 2));
      expect(watson.ran, isEmpty);
      watson.starter.dispose();
    });
  });

  test('an unlock looks at the screens if the displays were thought off', () {
    fakeAsync((async) {
      final watson = _Watson(async)..begin();
      watson.emit(const ScreenLocked());
      watson.emit(const ScreensAsleep());
      watson.connect(const [_dell]);
      async.elapse(const Duration(minutes: 1));
      // Their coming on was not told.
      watson.emit(const ScreenUnlocked());
      async.elapse(_settle);
      expect(watson.ran, hasLength(1));
      watson.starter.dispose();
    });
  });

  group('as Watson starts', () {
    test('a screen not there when it last looked starts the scene', () {
      fakeAsync((async) {
        final record = StartRecord()..screens = {};
        final watson = _Watson(async, record: record, connected: [_dell])
          ..begin();
        expect(watson.ran, hasLength(1));
        expect(record.screens, {'DEL:41A2:12345'});
        watson.starter.dispose();
      });
    });

    test('one there last time too does not', () {
      fakeAsync((async) {
        final record = StartRecord()..screens = {'DEL:41A2:12345'};
        final watson = _Watson(async, record: record, connected: [_dell])
          ..begin();
        expect(watson.ran, isEmpty);
        watson.starter.dispose();
      });
    });

    test('nor does any the first time Watson looks', () {
      fakeAsync((async) {
        final record = StartRecord();
        final watson = _Watson(async, record: record, connected: [_dell])
          ..begin();
        expect(watson.ran, isEmpty);
        expect(record.screens, {'DEL:41A2:12345'});
        watson.starter.dispose();
      });
    });

    test('the look is not lost to an unlock as things settle', () {
      fakeAsync((async) {
        final record = StartRecord()..screens = {};
        final watson = _Watson(async, record: record, connected: [_dell]);
        watson.starter.begin();
        async.elapse(const Duration(seconds: 5));
        watson.emit(const ScreenUnlocked());
        async.elapse(_settle);
        expect(watson.ran, hasLength(1));
        watson.starter.dispose();
      });
    });
  });

  test('built-in screens are never noted nor start anything', () {
    fakeAsync((async) {
      final record = StartRecord();
      final watson = _Watson(async, record: record)..begin();
      watson.connect(const [_laptop]);
      async.elapse(_steady);
      expect(record.screens, isEmpty);
      watson.starter.dispose();
    });
  });

  group('while the screen is locked', () {
    test('a screen connected waits for the unlock', () {
      fakeAsync((async) {
        final watson = _Watson(async)..begin();
        watson.emit(const ScreenLocked());
        watson.connect(const [_dell]);
        async.elapse(const Duration(minutes: 10));
        expect(watson.ran, isEmpty);

        watson.emit(const ScreenUnlocked());
        async.elapse(_settle);
        expect(watson.ran, hasLength(1));
        expect(
          watson.told.single,
          'DELL U2723QE was connected at 08:00, started late at 08:10.',
        );
        watson.starter.dispose();
      });
    });

    test('one connected just after the unlock waits for the settle', () {
      fakeAsync((async) {
        final watson = _Watson(async)..begin();
        watson.emit(const ScreenLocked());
        async.elapse(const Duration(minutes: 1));
        watson.emit(const ScreenUnlocked());
        watson.connect(const [_dell]);
        async.elapse(const Duration(seconds: 6));
        expect(watson.ran, isEmpty);
        async.elapse(_settle);
        expect(watson.ran, hasLength(1));
        watson.starter.dispose();
      });
    });

    test('a second scene waits when the lock comes during the first', () {
      fakeAsync((async) {
        const scenes = [
          Scene(name: 'Desk', steps: ['Mail']),
          Scene(name: 'Big', steps: ['Chat']),
        ];
        final desktop = FakeDesktop();
        final ran = <String>[];
        final at = DateTime(2026, 12, 28, 8);
        final starter =
            SceneStarter(
              record: StartRecord(),
              desktop: desktop,
              now: () => at.add(async.elapsed),
              start: (scene) async {
                ran.add(scene.name);
                // Placing windows can take a while.
                await Future<void>.delayed(const Duration(seconds: 15));
                return (opened: 1, of: 1);
              },
              busy: (_) => false,
              settle: _settle,
              steady: _steady,
            )..update(
              scenes: scenes,
              starts: const [],
              screens: const [
                _start,
                ScreenStart(scene: 'Big', screen: 'GSM:5B7F:6789', name: 'LG'),
              ],
              on: true,
            );
        starter.begin();
        async.elapse(_settle);
        desktop.connected = [_dell, _lg];
        starter.onEvent(const ScreensChanged());
        async.elapse(_steady + const Duration(seconds: 5));
        starter.onEvent(const ScreenLocked());
        async.elapse(const Duration(minutes: 1));
        expect(ran, ['Desk']);

        starter.onEvent(const ScreenUnlocked());
        async.elapse(const Duration(minutes: 1));
        expect(ran, ['Desk', 'Big']);
        starter.dispose();
      });
    });

    test('a scene started is not started again for the same screen', () {
      fakeAsync((async) {
        const scenes = [
          Scene(name: 'Desk', steps: ['Mail']),
          Scene(name: 'Big', steps: ['Chat']),
        ];
        final desktop = FakeDesktop();
        final ran = <String>[];
        final at = DateTime(2026, 12, 28, 8);
        final starter =
            SceneStarter(
              record: StartRecord(),
              desktop: desktop,
              now: () => at.add(async.elapsed),
              start: (scene) async {
                ran.add(scene.name);
                await Future<void>.delayed(const Duration(seconds: 15));
                return (opened: 1, of: 1);
              },
              // Started 15 minutes ago or more no longer counts as busy.
              busy: (_) => false,
              settle: _settle,
              steady: _steady,
            )..update(
              scenes: scenes,
              starts: const [],
              screens: const [
                _start,
                ScreenStart(scene: 'Big', screen: 'DEL:41A2:12345', name: 'D'),
              ],
              on: true,
            );
        starter.begin();
        async.elapse(_settle);
        desktop.connected = [_dell];
        starter.onEvent(const ScreensChanged());
        async.elapse(_steady + const Duration(seconds: 5));
        starter.onEvent(const ScreenLocked());
        async.elapse(const Duration(minutes: 20));
        expect(ran, ['Desk']);

        starter.onEvent(const ScreenUnlocked());
        async.elapse(const Duration(minutes: 1));
        expect(ran, ['Desk', 'Big']);
        starter.dispose();
      });
    });

    test('nor once turned off and on again meanwhile', () {
      fakeAsync((async) {
        final watson = _Watson(async)..begin();
        watson.emit(const ScreenLocked());
        watson.connect(const [_dell]);
        async.elapse(const Duration(minutes: 1));
        for (final on in [false, true]) {
          watson.starter.update(
            scenes: const [_scene],
            starts: const [],
            screens: const [_start],
            on: on,
          );
        }
        watson.emit(const ScreenUnlocked());
        async.elapse(_settle);
        expect(watson.ran, isEmpty);
        watson.starter.dispose();
      });
    });

    test('counted from when it came, though that was just after a wake', () {
      fakeAsync((async) {
        final watson = _Watson(async)..begin();
        watson.emit(const ComputerSleeping());
        watson.emit(const ComputerWoke());
        async.elapse(const Duration(seconds: 2));
        watson.emit(const ScreenLocked());
        watson.connect(const [_dell]);
        async.elapse(const Duration(hours: 4));
        watson.emit(const ScreenUnlocked());
        async.elapse(_settle + _steady);
        expect(watson.ran, isEmpty);
        watson.starter.dispose();
      });
    });

    test('a lock just after a wake does not lose one connected later', () {
      fakeAsync((async) {
        final watson = _Watson(async, connected: const [_lg])..begin();
        watson.emit(const ComputerSleeping());
        watson.emit(const ComputerWoke());
        async.elapse(const Duration(seconds: 1));
        watson.emit(const ScreensChanged());
        async.elapse(const Duration(seconds: 1));
        watson.emit(const ScreenLocked());
        async.elapse(const Duration(minutes: 45));
        watson.connect(const [_lg, _dell]);
        async.elapse(const Duration(minutes: 1));
        watson.emit(const ScreenUnlocked());
        async.elapse(_settle);
        expect(watson.ran, hasLength(1));
        watson.starter.dispose();
      });
    });

    test('one connected while the screens cannot be read waits for them', () {
      fakeAsync((async) {
        final watson = _Watson(async)..begin();
        watson.emit(const ScreenLocked());
        watson.desktop.screensFail = true;
        watson.connect(const [_dell]);
        async.elapse(const Duration(minutes: 1));
        watson.desktop.screensFail = false;
        watson.emit(const ScreenUnlocked());
        async.elapse(_settle);
        expect(watson.ran, hasLength(1));
        watson.starter.dispose();
      });
    });

    test('a look that failed leaves no old time behind', () {
      fakeAsync((async) {
        final watson = _Watson(async)..begin();
        watson.emit(const ComputerSleeping());
        watson.emit(const ComputerWoke());
        watson.desktop.screensFail = true;
        async.elapse(const Duration(seconds: 1));
        watson.emit(const ScreensChanged());
        async.elapse(const Duration(minutes: 1));
        watson.desktop.screensFail = false;
        async.elapse(const Duration(minutes: 45));
        watson.connect(const [_dell]);
        async.elapse(_steady);
        expect(watson.ran, hasLength(1));
        watson.starter.dispose();
      });
    });

    test('but not for more than half an hour', () {
      fakeAsync((async) {
        final watson = _Watson(async)..begin();
        watson.emit(const ScreenLocked());
        watson.connect(const [_dell]);
        async.elapse(const Duration(minutes: 31));
        watson.emit(const ScreenUnlocked());
        async.elapse(_settle);
        expect(watson.ran, isEmpty);
        watson.starter.dispose();
      });
    });

    test('nor when the screen has gone again by then', () {
      fakeAsync((async) {
        final watson = _Watson(async)..begin();
        watson.emit(const ScreenLocked());
        watson.connect(const [_dell]);
        async.elapse(const Duration(minutes: 1));
        watson.connect(const []);
        async.elapse(const Duration(minutes: 1));
        watson.emit(const ScreenUnlocked());
        async.elapse(_settle);
        expect(watson.ran, isEmpty);
        watson.starter.dispose();
      });
    });
  });

  test('nothing starts until it is turned on, nor for screens before', () {
    fakeAsync((async) {
      final record = StartRecord();
      final watson = _Watson(async, record: record, on: false)..begin();
      watson.connect(const [_dell]);
      async.elapse(_steady);
      expect(watson.ran, isEmpty);
      // Still noted, so turning it on later starts nothing for it.
      expect(record.screens, {'DEL:41A2:12345'});
      watson.starter.update(
        scenes: const [_scene],
        starts: const [],
        screens: const [_start],
        on: true,
      );
      async.elapse(const Duration(minutes: 1));
      expect(watson.ran, isEmpty);
      watson.starter.dispose();
    });
  });

  test('not while the scene is starting or started a moment ago', () {
    fakeAsync((async) {
      final watson = _Watson(async)..begin();
      watson.busy = true;
      watson.connect(const [_dell]);
      async.elapse(_steady);
      expect(watson.ran, isEmpty);
      expect(watson.desktop.shown, isEmpty);
      watson.starter.dispose();
    });
  });

  test('screens that cannot be read start nothing and note nothing', () {
    fakeAsync((async) {
      final record = StartRecord()..screens = {};
      final watson = _Watson(async, record: record);
      watson.desktop.screensFail = true;
      watson.begin();
      expect(record.screens, isEmpty);
      expect(watson.ran, isEmpty);
      watson.starter.dispose();
    });
  });

  test('the screens last seen are kept from one run of Watson to the next', () {
    final folder = Directory.systemTemp.createTempSync('watson-screens');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/scene-starts.json');
    expect(StartRecord(file: file).screens, isNull);
    StartRecord(file: file)
      ..screens = {'GSM:5B7F:6789', 'DEL:41A2:12345'}
      ..save();
    expect(StartRecord(file: file).screens, {
      'DEL:41A2:12345',
      'GSM:5B7F:6789',
    });
  });

  group('a screen as the system describes it', () {
    /// An EDID made by DEL, product 0x41A2, serial 12345, and named.
    List<int> edid({int vendor = 0x10AC, String? name = 'DELL U2723QE'}) {
      final bytes = List<int>.filled(128, 0);
      bytes.setRange(0, 8, [0, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0]);
      bytes[8] = vendor >> 8;
      bytes[9] = vendor & 0xFF;
      bytes[10] = 0xA2;
      bytes[11] = 0x41;
      bytes.setRange(12, 16, [0x39, 0x30, 0, 0]);
      if (name != null) {
        // The second descriptor names it, ended by a line feed.
        bytes.setRange(72, 77, [0, 0, 0, 0xFC, 0]);
        final text = [...name.codeUnits, 0x0A];
        bytes.setRange(77, 77 + text.length, text);
      }
      return bytes;
    }

    test('is known by its maker, product and serial from its EDID', () {
      final screen = Screen.fromNative({'edid': edid(), 'builtIn': false})!;
      expect(screen.id, 'DEL:41A2:12345');
      expect(screen.name, 'DELL U2723QE');
      expect(screen.builtIn, isFalse);
    });

    test('the serial in words comes before the number', () {
      // Two monitors of a kind, as on a desk with a pair, may share the
      // number and differ only in the serial written out.
      final bytes = edid(vendor: 0x4C2D, name: 'C32F39M');
      bytes.setRange(90, 95, [0, 0, 0, 0xFF, 0]);
      final text = [...'HCPN704416'.codeUnits, 0x0A, 0x20, 0x20];
      bytes.setRange(95, 95 + text.length, text);
      final screen = Screen.fromNative({'edid': bytes})!;
      expect(screen.id, 'SAM:41A2:HCPN704416');
      expect(screen.name, 'C32F39M');
      expect(
        Screen.fromNative({
          'vendor': 0x4C2D,
          'product': 0x41A2,
          'serial': 12345,
          'serialText': 'HCPN704416',
        })!.id,
        'SAM:41A2:HCPN704416',
      );
    });

    test('the name the system gives comes first', () {
      final screen = Screen.fromNative({'edid': edid(), 'name': 'Dell 27'})!;
      expect(screen.name, 'Dell 27');
    });

    test('the same from the numbers a Mac gives', () {
      final screen = Screen.fromNative({
        'vendor': 0x10AC,
        'product': 0x41A2,
        'serial': 12345,
        'name': 'DELL U2723QE',
      })!;
      expect(screen.id, 'DEL:41A2:12345');
    });

    test('with no serial, by maker and product alone', () {
      final screen = Screen.fromNative({
        'vendor': 0x1E6D, // GSM
        'product': 0x5B7F,
        'serial': 0,
        'name': 'LG HDR 4K',
      })!;
      expect(screen.id, 'GSM:5B7F');
    });

    test('with no EDID, by its make and model', () {
      final screen = Screen.fromNative({'make': 'Dell', 'name': 'U2723QE'})!;
      expect(screen.id, 'model:Dell U2723QE');
      expect(screen.name, 'U2723QE');
    });

    test('a maker code that is not letters is not taken', () {
      expect(Screen.makerLetters(0x10AC), 'DEL');
      expect(Screen.makerLetters(0x4C2D), 'SAM');
      expect(Screen.makerLetters(0), isNull);
      final screen = Screen.fromNative({
        'edid': edid(vendor: 0),
        'make': 'Odd',
      })!;
      expect(screen.id, 'model:Odd DELL U2723QE');
    });

    test('nothing to know it by is no screen', () {
      expect(Screen.fromNative({'builtIn': true}), isNull);
      expect(Screen.fromNative('DEL'), isNull);
    });

    test('two of one model are told apart by the end of the serial', () {
      expect(
        Screen.namesOf(const [
          Screen(id: 'SAM:0F9A:HNMR500123', name: 'C32F39M'),
          Screen(id: 'SAM:0F9A:HNMR500456', name: 'C32F39M'),
          Screen(id: 'model:Acme Wide', name: 'Wide'),
        ]),
        {
          'SAM:0F9A:HNMR500123': 'C32F39M …0123',
          'SAM:0F9A:HNMR500456': 'C32F39M …0456',
          'model:Acme Wide': 'Wide',
        },
      );
    });

    test('built-in is said', () {
      final screen = Screen.fromNative({
        'edid': edid(name: null),
        'builtIn': true,
      })!;
      expect(screen.builtIn, isTrue);
      expect(screen.name, 'DEL');
    });
  });

  group('screen starts in Settings', () {
    test('are kept with the times, one for each scene', () {
      const time = SceneStart(scene: 'Desk', hour: 9, minute: 0);
      final json = const Settings(
        scenes: [_scene],
        sceneStarts: [time],
        screenStarts: [_start],
      ).toJson();
      expect(json['sceneStarts'], [
        time.toJson(),
        {
          'scene': 'Desk',
          'screen': {'id': 'DEL:41A2:12345', 'name': 'DELL U2723QE'},
        },
      ]);
      final read = Settings.fromJson({
        'sceneStarts': [
          ...json['sceneStarts']! as List,
          {
            'scene': 'desk',
            'screen': {'id': 'GSM:5B7F', 'name': 'LG'},
          },
          {'scene': 'Desk', 'screen': 'DEL'},
          {
            'scene': '',
            'screen': {'id': 'GSM:5B7F'},
          },
          {
            'scene': 'Home',
            'screen': {'id': '', 'name': 'LG'},
          },
        ],
      });
      expect(read.sceneStarts, [time]);
      expect(read.screenStarts, [_start]);
    });

    test('a screen with no name saved is called by its id', () {
      expect(
        ScreenStart.fromJson({
          'scene': 'Desk',
          'screen': {'id': 'GSM:5B7F'},
        })!.name,
        'GSM:5B7F',
      );
    });

    test('a scene removed takes its screen start with it', () {
      final fakes = Fakes();
      fakes.settings.write(
        const Settings(scenes: [_scene], screenStarts: [_start]),
      );
      final container = ProviderContainer(overrides: fakes.overrides);
      addTearDown(container.dispose);
      container.read(settingsProvider.notifier).setScenes(const []);
      expect(fakes.settings.read().screenStarts, isEmpty);
    });
  });
}
