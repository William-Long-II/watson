import 'package:flutter_test/flutter_test.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/scenes/scene.dart';
import 'package:watson/scenes/scene_runs.dart';
import 'package:watson/switcher/windows_source.dart';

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

  test('Arc, Zen and LibreWolf are known by name and left alone, though '
      'another browser opens web addresses', () async {
    final windows = [
      _window(1, path: r'C:\Program Files\Zen Browser\zen.exe'),
      _window(2, path: '/Applications/Arc.app'),
      _window(3, path: '/usr/bin/librewolf'),
    ];
    for (final window in windows) {
      runs.opened(_work, window);
    }
    switcher
      ..open = windows
      ..tabTitles = {
        for (final window in windows) window.id: ['One tab'],
      }
      ..programs = {
        'https://example.com': [_chromePath],
      };

    final closing = await close();

    expect(switcher.changed, isEmpty);
    expect(closing.detail, contains('zen (it may have other tabs now)'));
  });

  test('only the browsers listed are asked for their tabs, so another '
      'with one tab read is still left alone', () async {
    const arc = r'C:\Users\sam\AppData\Local\Arc\Arc.exe';
    final browser = _window(1, path: arc);
    final chrome = _window(2, path: _chromePath);
    runs
      ..opened(_work, browser)
      ..opened(_work, chrome);
    switcher
      ..open = [browser, chrome]
      ..tabTitles = {
        1: ['One tab'],
        2: ['One tab'],
      }
      ..onChange = () => switcher.open = [browser];

    await close();

    expect(switcher.asked, [
      [2],
    ]);
    expect(switcher.changed, [(2, WindowChange.close)]);
  });

  test('a browser known by name is known by its whole file name only', () {
    for (final path in [
      r'C:\Users\sam\AppData\Local\Arc\Arc.exe',
      '/Applications/Arc.app',
      '/usr/lib/zen/zen',
      r'C:\Program Files\LibreWolf\librewolf.exe',
      '/Applications/LibreWolf.app',
      '/opt/zen-browser-bin/zen-bin',
      '/opt/zen/zen (deleted)',
      '/usr/lib/librewolf/librewolf-bin',
      r'C:\Program Files\Waterfox\waterfox.exe',
      '/Applications/Floorp.app',
    ]) {
      expect(WindowsSource.isOtherBrowser(path), isTrue, reason: path);
    }
    for (final path in [
      r'C:\Programs\ArcGIS\ArcGISPro.exe',
      '/usr/bin/zenity',
      r'C:\Nmap\zenmap.exe',
      '/Applications/Search.app',
      '/usr/bin/zen-bin-tools',
    ]) {
      expect(WindowsSource.isOtherBrowser(path), isFalse, reason: path);
    }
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
