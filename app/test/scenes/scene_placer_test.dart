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
      program: _code.toUpperCase(),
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
      ScenePlacer.belongsTo(update, r'C:\Users\sam\Discord\Update.exe', null),
      isFalse,
    );
    expect(ScenePlacer.belongsTo(update, null, 'discord'), isTrue);
    expect(
      ScenePlacer.belongsTo(update, '/opt/discord/Discord', null),
      isTrue,
      reason: 'same program file, wherever it is',
    );
    expect(
      ScenePlacer.belongsTo(
        _window(2, '/Applications/Safari.app'),
        '/Applications/Safari.app/',
        null,
      ),
      isTrue,
    );
    expect(ScenePlacer.belongsTo(update, null, null), isTrue);
  });

  test('another program\'s new window is not taken', () async {
    opensAt(1, [_window(5, _chrome)]);

    final placed = await placer.watch(
      before: const [],
      place: _left,
      program: _code,
    );

    expect(placed, isFalse);
    expect(switcher.placed, isEmpty);
    expect(
      switcher.looks,
      placer.within.inMilliseconds ~/ placer.every.inMilliseconds,
      reason: 'looked until the time was up, then let it be',
    );
  });

  test('with no new window, the program\'s window in front is taken, '
      'but not at once', () async {
    final browser = _window(4, _chrome);
    switcher.open = [browser, _window(5, _code)];
    var looksBeforePlacing = 0;
    switcher.onLook = (looks) => looksBeforePlacing = looks + 1;

    final placed = await placer.watch(
      before: switcher.open,
      place: _left,
      program: _chrome,
    );

    expect(placed, isTrue);
    expect(switcher.placed.first, (4, ScenePart.left, 0));
    expect(
      looksBeforePlacing,
      placer.frontAfter.inMilliseconds ~/ placer.every.inMilliseconds,
      reason: 'a new window is waited for first',
    );
  });

  test('the window in front is never taken with no program to go by', () async {
    switcher.open = [_window(4, _chrome)];

    final placed = await placer.watch(before: switcher.open, place: _left);

    expect(placed, isFalse);
    expect(switcher.placed, isEmpty);
  });

  test('two lines of one app place two windows', () async {
    opensAt(1, [_window(8, _code)]);
    final first = await placer.watch(
      before: const [],
      place: _left,
      program: _code,
    );
    opensAt(switcher.looks + 1, [_window(9, _code), _window(8, _code)]);
    final second = await placer.watch(
      before: const [],
      place: const ScenePlace(ScenePart.right),
      program: _code,
    );

    expect([first, second], [isTrue, isTrue]);
    expect(switcher.placed, [
      (8, ScenePart.left, 0),
      (8, ScenePart.left, 0),
      (9, ScenePart.right, 0),
      (9, ScenePart.right, 0),
    ]);
  });
}
