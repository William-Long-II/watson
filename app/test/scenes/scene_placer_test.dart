import 'package:flutter_test/flutter_test.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/scenes/scene.dart';
import 'package:watson/scenes/scene_placer.dart';

import '../support/fakes.dart';

const _code = r'C:\Programs\Code\Code.exe';
const _chrome = r'C:\Programs\Chrome\chrome.exe';

OpenWindow _window(int id, String path, {String program = ''}) =>
    OpenWindow(id: id, title: 'Window $id', program: program, path: path);

const _left = ScenePlace(ScenePart.left);

void main() {
  late FakeWindowSwitcher switcher;
  late ScenePlacer placer;
  late List<Duration> waits;

  setUp(() {
    switcher = FakeWindowSwitcher();
    waits = [];
    placer = ScenePlacer(switcher, wait: (time) async => waits.add(time));
  });

  /// [later] become the open windows from the look numbered [at].
  void opensAt(int at, List<OpenWindow> later) {
    switcher.onLook = (looks) {
      if (looks == at) switcher.open = later;
    };
  }

  test('places the new window of the program that opens the step', () async {
    final other = _window(1, _chrome);
    switcher.open = [other];
    opensAt(3, [_window(2, _chrome), _window(3, _code), other]);

    final placed = await placer.watch(
      before: [other],
      place: const ScenePlace(ScenePart.right, screen: 2),
      programs: [_code.toUpperCase()],
    );

    expect(placed, isTrue);
    expect(switcher.placed, [(3, ScenePart.right, 2), (3, ScenePart.right, 2)]);
    expect(waits.last, placer.settle, reason: 'placed again once settled');
  });

  test('a launcher\'s window is known by its file or the app\'s name', () {
    final update = _window(
      1,
      r'C:\Users\sam\AppData\Local\Discord\app-1.0\Discord.exe',
      program: 'Discord',
    );
    expect(
      ScenePlacer.belongsTo(update, [r'C:\Users\sam\Discord\Update.exe'], null),
      isFalse,
    );
    expect(ScenePlacer.belongsTo(update, const [], 'discord'), isTrue);
    expect(
      ScenePlacer.belongsTo(update, ['/opt/discord/Discord'], null),
      isTrue,
      reason: 'same program file, wherever it is',
    );
    expect(
      ScenePlacer.belongsTo(_window(2, '/Applications/Safari.app'), [
        '/Applications/Safari.app/',
      ], null),
      isTrue,
    );
    expect(ScenePlacer.belongsTo(update, const [], null), isFalse);
  });

  test('another program\'s new window is not taken', () async {
    opensAt(1, [_window(5, _chrome)]);

    final placed = await placer.watch(
      before: const [],
      place: _left,
      programs: [_code],
    );

    expect(placed, isFalse);
    expect(switcher.placed, isEmpty);
    expect(
      switcher.looks,
      placer.within.inMilliseconds ~/ placer.every.inMilliseconds,
      reason: 'looked until the time was up, then let it be',
    );
  });

  test('with no new window, the program\'s window in front is taken once '
      'it changes, but not at once', () async {
    final browser = _window(4, _chrome);
    switcher.open = [browser, _window(5, _code)];
    var looksBeforePlacing = 0;
    switcher.onLook = (looks) {
      // A tab opens in the browser already in front: its title changes.
      if (looks == 1) {
        switcher.open = [
          OpenWindow(id: 4, title: 'New tab', program: '', path: _chrome),
          _window(5, _code),
        ];
      }
      if (switcher.placed.isEmpty) looksBeforePlacing = looks + 1;
    };

    final placed = await placer.watch(
      before: switcher.open,
      place: _left,
      programs: [_chrome],
    );

    expect(placed, isTrue);
    expect(switcher.placed.first, (4, ScenePart.left, 0));
    expect(
      looksBeforePlacing,
      placer.frontAfter.inMilliseconds ~/ placer.every.inMilliseconds,
      reason: 'a new window is waited for first',
    );
  });

  test('the program\'s window in front is not taken if it was there all '
      'along: the new one is', () async {
    final old = _window(1, _code);
    switcher.open = [old, _window(9, _chrome)];
    // The new window takes 5 s to show.
    final at = 5000 ~/ placer.every.inMilliseconds;
    opensAt(at, [_window(2, _code), old, _window(9, _chrome)]);

    final placed = await placer.watch(
      before: switcher.open,
      place: _left,
      programs: [_code],
    );

    expect(placed, isTrue);
    expect(switcher.placed, [(2, ScenePart.left, 0), (2, ScenePart.left, 0)]);
  });

  test('an open window of the app that did not come forward is taken at '
      'the last look, and none after', () async {
    final old = _window(1, _code);
    final other = _window(9, _chrome);
    switcher.open = [other, old];
    var looksBeforePlacing = 0;
    switcher.onLook = (looks) {
      if (switcher.placed.isEmpty) looksBeforePlacing = looks + 1;
    };

    final placed = await placer.watch(
      before: switcher.open,
      place: _left,
      programs: [_code],
    );

    expect(placed, isTrue);
    expect(switcher.placed.first, (1, ScenePart.left, 0));
    expect(
      looksBeforePlacing,
      placer.frontUntil.inMilliseconds ~/ placer.every.inMilliseconds - 1,
    );
  });

  test('a window of the app that was not open before is not taken after '
      'the wait for one in front', () async {
    switcher.open = [_window(9, _chrome)];
    // The user opens one later themselves.
    final at = 10000 ~/ placer.every.inMilliseconds;
    opensAt(at, [_window(1, _code), _window(9, _chrome)]);

    final placed = await placer.watch(
      before: switcher.open,
      place: _left,
      programs: [_code],
    );

    expect(placed, isTrue, reason: 'a new window, within 15 s');
    switcher.placed.clear();
    final late = 16000 ~/ placer.every.inMilliseconds;
    opensAt(switcher.looks + late, [_window(2, _code), _window(9, _chrome)]);
    expect(
      await placer.watch(
        before: [_window(9, _chrome)],
        place: _left,
        programs: [_code],
      ),
      isFalse,
    );
  });

  test('nothing is taken when nothing ties a window to the line', () async {
    opensAt(1, [_window(5, _chrome)]);

    final placed = await placer.watch(before: const [], place: _left);

    expect(placed, isFalse);
    expect(switcher.placed, isEmpty);
    expect(switcher.looks, 0, reason: 'not even looked for');
  });

  test('an app listed with no window of its own is not taken', () async {
    // macOS lists an app that is starting as itself, with no window.
    switcher.onLook = (looks) {
      if (looks == 1) {
        switcher.open = [
          const OpenWindow(
            id: 2,
            title: 'Code',
            program: 'App',
            path: _code,
            isApp: true,
          ),
        ];
      }
      if (looks == 4) switcher.open = [_window(3, _code)];
    };

    final placed = await placer.watch(
      before: const [],
      place: _left,
      programs: [_code],
    );

    expect(placed, isTrue);
    expect(switcher.placed.first, (3, ScenePart.left, 0));
  });

  test(
    'a splash screen that goes is passed over for the window after it',
    () async {
      switcher.onLook = (looks) {
        if (looks == 1) switcher.open = [_window(1, _code)];
        // Gone by the look after the settle.
        if (looks == 2) switcher.open = const [];
        if (looks == 4) switcher.open = [_window(2, _code)];
      };

      final placed = await placer.watch(
        before: const [],
        place: _left,
        programs: [_code],
      );

      expect(placed, isTrue);
      expect(switcher.placed, [
        (1, ScenePart.left, 0),
        (2, ScenePart.left, 0),
        (2, ScenePart.left, 0),
      ]);
    },
  );

  test(
    'lines of one app waiting together get their windows in order',
    () async {
      // Neither window shows before the second line begins.
      switcher.onLook = (looks) {
        if (looks == 5) switcher.open = [_window(1, _code)];
        if (looks == 9) switcher.open = [_window(2, _code), _window(1, _code)];
      };

      final placed = await Future.wait([
        placer.watch(before: const [], place: _left, programs: [_code]),
        placer.watch(
          before: const [],
          place: const ScenePlace(ScenePart.right),
          programs: [_code],
        ),
      ]);

      expect(placed, [isTrue, isTrue]);
      expect(switcher.placed.toSet(), {
        (1, ScenePart.left, 0),
        (2, ScenePart.right, 0),
      });
    },
  );

  test('a line with no place takes its window, so a later line does not '
      'move it', () async {
    switcher.onLook = (looks) {
      if (looks == 5) switcher.open = [_window(1, _code)];
      if (looks == 9) switcher.open = [_window(2, _code), _window(1, _code)];
    };

    final placed = await Future.wait([
      placer.watch(before: const [], programs: [_code]),
      placer.watch(before: const [], place: _left, programs: [_code]),
    ]);

    expect(placed, [isTrue, isTrue]);
    expect(switcher.placed.toSet(), {(2, ScenePart.left, 0)});
  });

  test('a Store app\'s window is known by its package', () {
    const paint = OpenWindow(
      id: 1,
      title: 'Untitled - Paint',
      program: 'mspaint.exe',
      path:
          r'C:\Program Files\WindowsApps\Microsoft.Paint_11.2410.281.0_x64__'
          r'8wekyb3d8bbwe\PaintApp\mspaint.exe',
    );
    const id = r'shell:AppsFolder\Microsoft.Paint_8wekyb3d8bbwe!App';
    expect(ScenePlacer.belongsTo(paint, const [id], 'Paint'), isTrue);
    expect(
      ScenePlacer.belongsTo(paint, const [
        r'shell:AppsFolder\Microsoft.WindowsNotepad_8wekyb3d8bbwe!App',
      ], 'Notepad'),
      isFalse,
      reason: 'same publisher, another package',
    );
    expect(
      ScenePlacer.belongsTo(paint, const [
        r'shell:AppsFolder\Microsoft.Paint_otherpublisher!App',
      ], null),
      isFalse,
    );
  });

  test('a Linux window is known by the class its desktop file gives', () {
    const chrome = OpenWindow(
      id: 1,
      title: 'New Tab - Google Chrome',
      program: 'Google-chrome',
      path: '/opt/google/chrome/chrome',
    );
    expect(
      ScenePlacer.belongsTo(chrome, const [
        '/opt/google/chrome/google-chrome',
      ], 'Google Chrome'),
      isFalse,
      reason: 'neither the launcher nor the name is the window\'s',
    );
    expect(
      ScenePlacer.belongsTo(chrome, const [
        '/opt/google/chrome/google-chrome',
        'google-chrome',
      ], null),
      isTrue,
    );
  });

  test('two lines of one app place two windows', () async {
    opensAt(1, [_window(8, _code)]);
    final first = await placer.watch(
      before: const [],
      place: _left,
      programs: [_code],
    );
    opensAt(switcher.looks + 1, [_window(9, _code), _window(8, _code)]);
    final second = await placer.watch(
      before: const [],
      place: const ScenePlace(ScenePart.right),
      programs: [_code],
    );

    expect([first, second], [isTrue, isTrue]);
    expect(switcher.placed, [
      (8, ScenePart.left, 0),
      (8, ScenePart.left, 0),
      (9, ScenePart.right, 0),
      (9, ScenePart.right, 0),
    ]);
  });

  test(
    'a slow first window of one app is not taken by the line after it',
    () async {
      const right = ScenePlace(ScenePart.right);
      // The first window shows at any time from about 3 s to 6 s; the
      // lines look in turn, so each look number is one line's look.
      for (var at = 22; at <= 48; at++) {
        final switcher = FakeWindowSwitcher();
        final placer = ScenePlacer(switcher, wait: (time) async {});
        switcher.onLook = (looks) {
          if (looks == at) switcher.open = [_window(1, _code)];
          if (looks == at + 20) {
            switcher.open = [_window(2, _code), _window(1, _code)];
          }
        };

        final placed = await Future.wait([
          placer.watch(before: const [], place: _left, programs: [_code]),
          placer.watch(before: const [], place: right, programs: [_code]),
        ]);

        expect(placed, [isTrue, isTrue], reason: 'window shown at look $at');
        expect(switcher.placed.toSet(), {
          (1, ScenePart.left, 0),
          (2, ScenePart.right, 0),
        }, reason: 'window shown at look $at');
      }
    },
  );

  test('a slow first window of a line with no place is not moved by the '
      'line after it', () async {
    for (var at = 22; at <= 48; at++) {
      final switcher = FakeWindowSwitcher();
      final placer = ScenePlacer(switcher, wait: (time) async {});
      switcher.onLook = (looks) {
        if (looks == at) switcher.open = [_window(1, _code)];
        if (looks == at + 20) {
          switcher.open = [_window(2, _code), _window(1, _code)];
        }
      };

      await Future.wait([
        placer.watch(before: const [], programs: [_code]),
        placer.watch(before: const [], place: _left, programs: [_code]),
      ]);

      expect(switcher.placed.toSet(), {
        (2, ScenePart.left, 0),
      }, reason: 'window shown at look $at');
    }
  });

  test('two apps already open are both placed when brought forward', () async {
    const spotify = r'C:\Programs\Spotify\Spotify.exe';
    const slack = r'C:\Programs\Slack\slack.exe';
    final other = _window(9, _chrome);
    final first = _window(1, spotify);
    final second = _window(2, slack);
    switcher.open = [other, first, second];
    final beforeFirst = switcher.open;
    // The first line brings Spotify forward; the second, Slack.
    final beforeSecond = [first, other, second];
    switcher.open = beforeSecond;
    switcher.onLook = (looks) {
      if (looks == 1) switcher.open = [second, first, other];
    };

    final placed = await Future.wait([
      placer.watch(before: beforeFirst, place: _left, programs: [spotify]),
      placer.watch(
        before: beforeSecond,
        place: const ScenePlace(ScenePart.right),
        programs: [slack],
      ),
    ]);

    expect(placed, [isTrue, isTrue]);
    expect(switcher.placed.toSet(), {
      (1, ScenePart.left, 0),
      (2, ScenePart.right, 0),
    });
  });

  test(
    'two apps already open are both placed when one stays in front',
    () async {
      const spotify = r'C:\Programs\Spotify\Spotify.exe';
      const slack = r'C:\Programs\Slack\slack.exe';
      final first = _window(1, spotify);
      final second = _window(2, slack);
      final other = _window(9, _chrome);
      // Slack was in front, and is again by the time anything is looked
      // at: Spotify's coming forward is not seen.
      switcher.open = [second, first, other];

      final placed = await Future.wait([
        placer.watch(before: switcher.open, place: _left, programs: [spotify]),
        placer.watch(
          before: switcher.open,
          place: const ScenePlace(ScenePart.right),
          programs: [slack],
        ),
      ]);

      expect(placed, [isTrue, isTrue]);
      expect(switcher.placed.toSet(), {
        (1, ScenePart.left, 0),
        (2, ScenePart.right, 0),
      });
    },
  );

  test('an open window one line took is not taken by another line of the '
      'same app', () async {
    final old = _window(1, _code);
    final other = _window(9, _chrome);
    switcher.open = [other, old];
    // Code comes forward, and no new window comes.
    opensAt(1, [old, other]);

    final placed = await Future.wait([
      placer.watch(before: [other, old], place: _left, programs: [_code]),
      placer.watch(
        before: [other, old],
        place: const ScenePlace(ScenePart.right),
        programs: [_code],
      ),
    ]);

    expect(placed, [isTrue, isFalse]);
    expect(switcher.placed.toSet(), {(1, ScenePart.left, 0)});
  });

  test('the window taken is told, and whether it is new', () async {
    final taken = <(int, bool)>[];
    void told(OpenWindow window, {required bool opened}) =>
        taken.add((window.id, opened));
    opensAt(1, [_window(2, _code)]);
    await placer.watch(before: const [], programs: [_code], taken: told);

    // A tab opens in the browser in front: no new window.
    final browser = _window(4, _chrome);
    switcher.open = [browser];
    switcher.onLook = (looks) => switcher.open = [
      OpenWindow(id: 4, title: 'New tab', program: '', path: _chrome),
    ];
    await placer.watch(
      before: [browser],
      place: _left,
      programs: [_chrome],
      taken: told,
    );

    expect(taken, [(2, true), (4, false)]);
  });

  test('a window of an app already open that the user opens later is not '
      'taken by a line with no place', () async {
    final old = _window(1, _code);
    final other = _window(9, _chrome);
    final taken = <(int, bool)>[];
    // Code comes forward, and no new window comes; at 4 s the user
    // opens one.
    switcher.open = [other, old];
    switcher.onLook = (looks) {
      if (looks == 1) switcher.open = [old, other];
      if (looks == 16) switcher.open = [_window(2, _code), old, other];
    };

    final took = await placer.watch(
      before: [other, old],
      programs: [_code],
      taken: (window, {required opened}) => taken.add((window.id, opened)),
    );

    expect(took, isTrue);
    expect(taken, [(1, false)]);
    expect(switcher.looks, lessThan(16), reason: 'stopped watching');
    expect(switcher.placed, isEmpty);
  });

  test('a line with no place leaves an open window it found for a later '
      'line to place', () async {
    final old = _window(1, _code);
    final other = _window(9, _chrome);
    switcher.open = [other, old];
    opensAt(1, [old, other]);

    final placed = await Future.wait([
      placer.watch(before: [other, old], programs: [_code]),
      placer.watch(before: [other, old], place: _left, programs: [_code]),
    ]);

    expect(placed, [isTrue, isTrue]);
    expect(switcher.placed, [(1, ScenePart.left, 0), (1, ScenePart.left, 0)]);
  });

  test('a line with no place passes over a splash screen that goes, and '
      'takes the window after it', () async {
    final taken = <(int, bool)>[];
    switcher.onLook = (looks) {
      if (looks == 1) switcher.open = [_window(1, _code)];
      // Gone by the look after the settle.
      if (looks == 2) switcher.open = const [];
      if (looks == 4) switcher.open = [_window(2, _code)];
    };

    final took = await placer.watch(
      before: const [],
      programs: [_code],
      taken: (window, {required opened}) => taken.add((window.id, opened)),
    );

    expect(took, isTrue);
    expect(taken, [(1, true), (2, true)]);
    expect(switcher.placed, isEmpty);
  });
}
