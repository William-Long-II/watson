import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/search/result.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/settings.dart';
import 'package:watson/switcher/windows_source.dart';

import '../support/fakes.dart';

void main() {
  const chromePath = r'C:\Program Files\Google\Chrome\Application\chrome.exe';
  const chrome = OpenWindow(
    id: 11,
    title: 'Inbox - Google Chrome',
    program: 'Google Chrome',
    path: chromePath,
  );
  const code = OpenWindow(
    id: 22,
    title: 'main.dart - watson - Visual Studio Code',
    program: 'Visual Studio Code',
    path: r'C:\Apps\Code.exe',
  );
  const notepad = OpenWindow(
    id: 33,
    title: 'Untitled',
    program: 'Notepad',
    path: r'C:\Windows\notepad.exe',
  );

  FakeWindowSwitcher switcher() => FakeWindowSwitcher()
    ..open = [chrome, code, notepad]
    ..tabTitles = {
      11: ['Inbox', 'Flutter docs', 'Pull requests'],
    };

  group('WindowsSource', () {
    late FakeWindowSwitcher fake;
    late WindowsSource source;

    Future<void> look({bool tabs = true}) async {
      fake = switcher();
      source = WindowsSource(fake);
      await source.look(tabs: tabs);
    }

    List<String> titles(String query) => [
      for (final result in source.search(query)) result.title,
    ];

    test('finds a window by letters of its title', () async {
      await look();

      final result = source.search('main.d').single;

      expect(result.title, code.title);
      expect(result.subtitle, 'Visual Studio Code');
      expect(result.kind, ResultKind.window);
      expect((result.action as FocusWindow).id, 22);
      expect(result.highlights, [0, 1, 2, 3, 4, 5]);
      expect(result.iconPath, code.path);
      expect(result.remembered, isFalse);
      expect(result.exclusive, isFalse);
    });

    List<String> actions(SearchResult result) => [
      for (final action in result.more) action.label,
    ];

    test(
      'a window can be minimised, moved to the next screen or closed',
      () async {
        fake = switcher();
        source = WindowsSource(fake, screens: () => 2);
        await source.look(tabs: false);

        expect(actions(source.search('notep').single), [
          'Minimise',
          'Move to next screen',
          'Close window',
        ]);
      },
    );

    test('not knowing how many screens there are, it is offered', () async {
      fake = switcher();
      source = WindowsSource(fake, screens: () => 0);
      await source.look(tabs: false);

      expect(
        actions(source.search('notep').single),
        contains('Move to next screen'),
      );
    });

    test('with one screen there is nowhere to move it', () async {
      fake = switcher();
      source = WindowsSource(fake, screens: () => 1);
      await source.look(tabs: false);

      expect(actions(source.search('notep').single), [
        'Minimise',
        'Close window',
      ]);
    });

    test('finds a window by its app when the title does not say', () async {
      await look();

      final result = source.search('notep').single;

      expect(result.title, 'Untitled');
      expect(result.highlights, isEmpty);
    });

    test('says nothing for one letter, or for scattered ones', () async {
      await look();

      expect(source.search(''), isEmpty);
      expect(source.search('u'), isEmpty);
      expect(source.search('utd'), isEmpty);
      expect(titles('un'), ['Untitled']);
    });

    test('sits under the app that would open another', () async {
      await look();

      // An app's prefix is 10000, a word start 8000, a substring 6000.
      expect(source.search('untit').single.score, inInclusiveRange(7000, 8000));
      expect(
        source.search('watson').single.score,
        inInclusiveRange(5000, 6000),
      );
    });

    test('finds a tab, under a window that matches as well', () async {
      await look();

      final results = source.search('inbox');

      expect(
        [for (final r in results) r.kind],
        [ResultKind.window, ResultKind.tab],
      );
      final tab = (results.last.action as FocusTab).tab;
      expect((tab.window.id, tab.index, tab.title), (11, 0, 'Inbox'));
      expect(results.last.subtitle, 'Google Chrome');
      expect(results.first.score, greaterThan(results.last.score));
    });

    test('asks only browsers for their tabs', () async {
      await look();

      expect(fake.asked, [
        [11],
      ]);
    });

    test('knows a browser by the name of its app on a Mac', () async {
      OpenWindow app(int id, String name) => OpenWindow(
        id: id,
        title: name,
        program: name,
        path: '/Applications/$name.app',
      );
      fake = FakeWindowSwitcher()
        ..open = [
          app(1, 'Safari'),
          app(2, 'Microsoft Edge'),
          app(3, 'Google Chrome'),
          app(4, 'Chromium'),
          app(5, 'Brave Browser'),
          app(6, 'Notes'),
        ];
      source = WindowsSource(fake);

      await source.look(tabs: true);

      expect(fake.asked, [
        [1, 2, 3, 4, 5],
      ]);
    });

    test('without tabs, no browser is asked and none is found', () async {
      await look(tabs: false);

      expect(fake.asked, isEmpty);
      expect(titles('flutter'), isEmpty);
    });

    test('w and a space lists every window, then every tab', () async {
      await look();

      final results = source.search('w ');

      expect(titles('w '), [
        chrome.title,
        code.title,
        'Untitled',
        'Inbox',
        'Flutter docs',
        'Pull requests',
      ]);
      expect(results.every((r) => r.exclusive), isTrue);
      expect(source.search('w'), isEmpty);
      expect(titles('wa'), [code.title]);
    });

    test('words after w must each be in the title or the app', () async {
      await look();

      expect(titles('w code main'), [code.title]);
      // "main" at the start, and "Code" where the title names the app.
      expect(source.search('w code main').single.highlights, [
        0, 1, 2, 3, //
        35, 36, 37, 38,
      ]);
      expect(titles('w chrome'), [
        chrome.title,
        'Inbox',
        'Flutter docs',
        'Pull requests',
      ]);
      expect(titles('w PULL'), ['Pull requests']);
    });

    test('w says so when nothing matches, or nothing is open', () async {
      await look();
      final none = source.search('w zebra').single;
      expect(none.title, 'No window has “zebra”');
      expect(none.action, isA<NoAction>());

      source.forget();
      expect(source.search('w ').single.title, 'No windows are open');
    });

    test('a closed window takes its tabs with it at once', () async {
      await look();
      fake
        ..open = [code]
        ..tabTitles = {};

      await source.look(tabs: true);

      expect(titles('w '), [code.title]);
    });

    test('shows the best few of many', () async {
      fake = FakeWindowSwitcher()
        ..open = [
          for (var i = 0; i < 20; i++)
            OpenWindow(id: i, title: 'Report $i', program: 'Word', path: ''),
        ];
      source = WindowsSource(fake);
      await source.look(tabs: true);

      expect(source.search('report'), hasLength(WindowsSource.shown));
      expect(source.search('w report'), hasLength(20));
      expect(source.search('report').first.iconPath, isNull);
    });
  });

  group('in the bar', () {
    late Fakes fakes;
    late ProviderContainer container;
    const shown = BarShown(nativeMs: 0, tookFocus: true);

    BarState state() => container.read(barControllerProvider);
    BarController controller() =>
        container.read(barControllerProvider.notifier);

    Future<void> start({Settings settings = const Settings()}) async {
      fakes = Fakes(apps: ['Notepad'])
        ..settings.write(settings.copyWith(webOffer: false))
        ..switcher.open = [chrome, code, notepad]
        ..switcher.tabTitles = {
          11: ['Inbox', 'Flutter docs'],
        };
      container = ProviderContainer(overrides: fakes.overrides);
      addTearDown(container.dispose);
      await controller().start();
      fakes.window.emit(shown);
      await pumpEventQueue();
    }

    test('a window is changed once the bar has gone', () async {
      await start();
      controller().setQuery('untitled');
      final window = state().selectedResult!;
      expect(window.kind, ResultKind.window);
      final hiddenBefore = <bool>[];
      var hides = fakes.window.hides;
      fakes.switcher.onChange = () {
        hiddenBefore.add(fakes.window.hides > hides);
        hides = fakes.window.hides;
      };

      for (final action in window.more) {
        await controller().run(window, action);
      }

      // So the bar is not in front when a window asks to save.
      expect(hiddenBefore, everyElement(isTrue));
      expect(hiddenBefore, hasLength(window.more.length));

      expect(fakes.switcher.changed, [
        for (final action in window.more) (33, (action as ChangeWindow).change),
      ]);
      expect(fakes.switcher.changed.last, (33, WindowChange.close));
      expect(fakes.window.hides, window.more.length);
      expect(fakes.switcher.focused, isEmpty);
    });

    test('what is open is asked each time the bar comes up', () async {
      await start();
      expect(fakes.switcher.looks, 1);

      fakes.window.emit(shown);
      await pumpEventQueue();

      expect(fakes.switcher.looks, 2);
    });

    test('an app comes first, then its window, each under a heading', () async {
      await start();

      controller().setQuery('notepad');

      expect(
        [for (final section in state().sections) section.title],
        ['Apps', 'Windows'],
      );
    });

    test('Enter switches to the window before the bar goes', () async {
      await start();
      controller().setQuery('main.dart');

      await controller().openSelected();

      expect(fakes.switcher.focused, [22]);
      expect(fakes.window.hides, 1);
      expect(fakes.usage.isEmpty, isTrue);
    });

    test('Enter on a tab shows that tab', () async {
      await start();
      controller().setQuery('flutter docs');
      expect(state().sections.single.title, 'Browser tabs');

      await controller().openSelected();

      expect(fakes.switcher.focusedTabs.single.title, 'Flutter docs');
      expect(fakes.window.hides, 1);
    });

    test('"Switch Window" is found by name and lists the windows', () async {
      await start();
      controller().setQuery('switch');
      expect(state().results.first.title, 'Switch Window');

      await controller().openSelected();

      expect(state().query, 'w ');
      expect(state().results.first.title, chrome.title);
      expect(state().results, hasLength(5));
    });

    test('only the icons not yet seen are read, and once', () async {
      await start();
      expect(fakes.icons.asked.last, [chromePath, code.path, notepad.path]);

      final loads = fakes.icons.loads;
      fakes.icons.icons[chromePath] = IconPixels(Uint8List(4), 1, 1);
      fakes.window.emit(shown);
      await pumpEventQueue();
      expect(fakes.icons.asked.last, [chromePath, code.path, notepad.path]);
      expect(fakes.icons.loads, loads + 1);
    });

    test('turned off, nothing is asked or found', () async {
      await start(settings: const Settings(openWindows: false));

      controller().setQuery('w ');

      expect(fakes.switcher.looks, 0);
      expect(
        state().results.where((r) => r.kind == ResultKind.window),
        isEmpty,
      );
      controller().setQuery('switch');
      expect(state().results, isEmpty);
    });

    test('turning it off forgets what was open', () async {
      await start();

      container.read(settingsProvider.notifier).setOpenWindows(false);
      container.read(settingsProvider.notifier).setOpenWindows(true);
      controller().setQuery('w ');

      expect(state().results.single.title, 'No windows are open');
    });

    test('without browser tabs, only windows are asked for', () async {
      await start(settings: const Settings(browserTabs: false));

      controller().setQuery('w ');

      expect(fakes.switcher.asked, isEmpty);
      expect(state().results, hasLength(3));
    });
  });

  group('a space after what is typed', () {
    late Fakes fakes;
    late ProviderContainer container;

    BarState state() => container.read(barControllerProvider);
    BarController controller() =>
        container.read(barControllerProvider.notifier);

    setUp(() async {
      fakes = Fakes(apps: ['Notepad'])
        ..files.files = [r'C:\Users\sam\Documents\notes.txt'];
      container = ProviderContainer(overrides: fakes.overrides);
      addTearDown(container.dispose);
      await controller().start();
    });

    test('does not stop an app being found', () {
      controller().setQuery('  notep ');

      expect(state().results.first.title, 'Notepad');
    });

    test('f and a space lists files', () {
      controller().setQuery('f ');

      expect(state().results.single.title, 'notes.txt');
    });

    test('"Find Files" is found by name and lists them', () async {
      controller().setQuery('find fi');
      expect(state().results.first.title, 'Find Files');

      await controller().openSelected();

      expect(state().query, 'f ');
      expect(state().results.single.title, 'notes.txt');
    });
  });

  test('the choices survive being saved', () {
    const settings = Settings(openWindows: false, browserTabs: false);
    final read = Settings.fromJson(settings.toJson());
    expect((read.openWindows, read.browserTabs), (false, false));
  });
}
