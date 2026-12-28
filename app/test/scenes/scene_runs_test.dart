import 'package:flutter_test/flutter_test.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/scenes/scene.dart';
import 'package:watson/scenes/scene_runs.dart';

import '../support/fakes.dart';

const _work = Scene(name: 'Work', steps: ['Paint']);
const _chromePath = r'C:\Programs\Chrome\chrome.exe';

OpenWindow _window(int id, {String path = r'C:\Windows\mspaint.exe'}) =>
    OpenWindow(id: id, title: 'Window $id', program: '', path: path);

void main() {
  late SceneRuns runs;
  late FakeWindowSwitcher switcher;

  setUp(() {
    runs = SceneRuns();
    switcher = FakeWindowSwitcher();
  });

  Future<SceneClosing> close({bool readTabs = true}) =>
      runs.close(_work, switcher, readTabs: readTabs, wait: () async {});

  test('with nothing recorded, nothing is closed and it says so', () async {
    runs.leftAlone(_work, 'Mail (it was open before the scene)');

    final closing = await close();

    expect(closing.title, 'Nothing of Work is open');
    expect(closing.detail, 'Left alone: Mail (it was open before the scene)');
    expect(switcher.changed, isEmpty);
  });

  test('when the windows could not be listed, it says so', () async {
    runs.unseen(_work);

    final closing = await close();

    expect(closing.title, 'Watson could not see which windows Work opened');
  });

  test('a window whose id another program has now is left alone', () async {
    runs.opened(_work, _window(3));
    switcher.open = [_window(3, path: r'C:\Programs\Other\other.exe')];

    final closing = await close();

    expect(switcher.changed, isEmpty);
    expect(closing.title, 'Nothing of Work is open');
    expect(runs.closable(_work, const []), isFalse, reason: 'record cleared');
  });

  test('a browser window is closed only with one tab in it', () async {
    final one = _window(1, path: _chromePath);
    final more = _window(2, path: _chromePath);
    runs
      ..opened(_work, one)
      ..opened(_work, more);
    switcher
      ..open = [one, more]
      ..tabTitles = {
        1: ['Mail'],
        2: ['Mail', 'News'],
      }
      ..onChange = () => switcher.open = [more];

    final closing = await close();

    expect(switcher.changed, [(1, WindowChange.close)]);
    expect(closing.title, 'Closed 1 window of Work');
    expect(closing.detail, 'Left alone: chrome (it may have other tabs now)');
    expect(runs.closable(_work, [more]), isTrue);
  });

  test('a browser window is left alone when tabs are not read', () async {
    final browser = _window(1, path: _chromePath);
    runs.opened(_work, browser);
    switcher
      ..open = [browser]
      ..tabTitles = {
        1: ['Mail'],
      };

    await close(readTabs: false);

    expect(switcher.changed, isEmpty);
    expect(switcher.asked, isEmpty);
  });

  test('is offered only while a recorded window is open', () {
    expect(runs.closable(_work, const []), isFalse);
    runs.opened(_work, _window(3));

    expect(runs.closable(_work, const []), isTrue, reason: 'not known');
    expect(runs.closable(_work, [_window(3)]), isTrue);
    expect(runs.closable(_work, [_window(4)]), isFalse);
  });

  test('what was left alone is said for the latest run only', () async {
    runs
      ..leftAlone(_work, 'Mail (no new window came)')
      ..begin(_work)
      ..leftAlone(_work, 'Notes (no new window came)');

    expect((await close()).detail, 'Left alone: Notes (no new window came)');
  });

  test('a browser that is not in the list is known by opening web '
      'addresses, and left alone', () async {
    const arc = r'C:\Users\sam\AppData\Local\Arc\Arc.exe';
    final browser = _window(1, path: arc);
    runs.opened(_work, browser);
    switcher
      ..open = [browser]
      ..programs = {
        'https://example.com': [arc],
      };

    final closing = await close();

    expect(switcher.changed, isEmpty);
    expect(closing.detail, 'Left alone: Arc (it may have other tabs now)');
  });

  test('a program whose name has a browser\'s name in it is not taken for '
      'one by opening web addresses', () async {
    final search = _window(1, path: r'C:\Programs\Search\search.exe');
    runs.opened(_work, search);
    switcher
      ..open = [search]
      ..programs = {
        'https://example.com': [r'C:\Users\sam\AppData\Local\Arc\Arc.exe'],
      }
      ..onChange = () => switcher.open = const [];

    await close();

    expect(switcher.changed, [(1, WindowChange.close)]);
  });

  test('a window recorded while closing waits is kept', () async {
    final first = _window(1);
    final later = _window(7);
    runs.opened(_work, first);
    switcher
      ..open = [first]
      ..onChange = () {
        switcher.open = [later];
        // A run of the scene still going takes a window meanwhile.
        runs.opened(_work, later);
      };

    await close();

    expect(runs.closable(_work, [later]), isTrue);
  });

  test('a window gone when the windows are listed is forgotten, so its id '
      'given again is not closed', () async {
    runs.opened(_work, _window(3));
    final mark = runs.mark;
    runs.opened(_work, _window(5));

    // Listed after the mark: 3 has gone; 5 was recorded since, so it
    // may have come after the list was taken.
    runs.forgetGone([_window(8)], mark: mark);
    switcher.open = [_window(3), _window(5)];
    switcher.onChange = () => switcher.open = [_window(3)];
    await close();

    expect(switcher.changed, [(5, WindowChange.close)]);
  });

  test('an empty list of windows forgets nothing', () {
    runs.opened(_work, _window(3));

    runs.forgetGone(const [], mark: runs.mark);

    expect(runs.closable(_work, [_window(3)]), isTrue);
  });
}
