import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:watson/browsers/browser_pages.dart';
import 'package:watson/browsers/browser_profiles.dart';
import 'package:watson/browsers/browsers_source.dart';
import 'package:watson/browsers/sqlite.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/search/keywords.dart';
import 'package:watson/search/result.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/providers.dart';
import 'package:watson/state/settings.dart';
import 'package:watson/web/web_search.dart';

import '../support/fakes.dart';
import 'sqlite_writer.dart';

BrowserPage page(String title, String url, [int? day]) => BrowserPage(
  title: title,
  url: url,
  visited: day == null ? null : DateTime(2026, 12, day),
);

void main() {
  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('watson-browsers-'));
  tearDown(() {
    try {
      temp.deleteSync(recursive: true);
    } on FileSystemException {
      // The OS clears its temporary folder in the end.
    }
  });

  File write(String path, String text) => File(path)
    ..createSync(recursive: true)
    ..writeAsStringSync(text);

  group('Chrome bookmarks', () {
    test('are read from every folder, in order', () {
      final pages = chromeBookmarks(
        jsonEncode({
          'roots': {
            'bookmark_bar': {
              'type': 'folder',
              'children': [
                {'type': 'url', 'name': 'GitHub', 'url': 'https://github.com/'},
                {
                  'type': 'folder',
                  'name': 'Work',
                  'children': [
                    {'type': 'url', 'name': ' ', 'url': 'https://example.com'},
                  ],
                },
              ],
            },
            'other': {
              'type': 'folder',
              'children': [
                {'type': 'url', 'name': 'Docs', 'url': 'file:///C:/docs.html'},
              ],
            },
          },
        }),
      );

      expect(
        [for (final page in pages) (page.title, page.url)],
        [
          ('GitHub', 'https://github.com/'),
          ('https://example.com', 'https://example.com'),
          ('Docs', 'file:///C:/docs.html'),
        ],
      );
    });

    test('pass over what a browser cannot be asked to open', () {
      final pages = chromeBookmarks(
        jsonEncode({
          'roots': {
            'other': {
              'children': [
                {'type': 'url', 'name': 'Tidy', 'url': 'javascript:void(0)'},
                {'type': 'url', 'name': 'Flags', 'url': 'chrome://flags'},
                {'type': 'url', 'name': 'No address'},
                'not a bookmark',
              ],
            },
          },
        }),
      );

      expect(pages, isEmpty);
    });

    test('a damaged file gives none', () {
      expect(chromeBookmarks('{"roots": '), isEmpty);
      expect(chromeBookmarks('[1, 2]'), isEmpty);
    });

    test('are read from the file of a profile', () {
      final file = write(
        p.join(temp.path, 'Default', 'Bookmarks'),
        jsonEncode({
          'roots': {
            'other': {
              'children': [
                {'type': 'url', 'name': 'News', 'url': 'https://news.example'},
              ],
            },
          },
        }),
      );

      final read = readBrowserFile(
        BrowserFamily.chrome,
        file.path,
        bookmarks: true,
        history: true,
      );

      expect(read!.bookmarks.single.title, 'News');
      expect(read.history, isEmpty);
      expect(
        readBrowserFile(
          BrowserFamily.chrome,
          file.path,
          bookmarks: false,
          history: true,
        )!.bookmarks,
        isEmpty,
      );
    });
  });

  group('the profiles of each browser', () {
    /// Where this OS's Chrome, and Firefox, keep their profiles under
    /// [temp], with the environment that says so.
    ({String chrome, String firefox, Map<String, String> environment})
    places() {
      final home = temp.path;
      if (Platform.isWindows) {
        final local = p.join(home, 'Local');
        final roaming = p.join(home, 'Roaming');
        return (
          chrome: p.join(local, 'Google', 'Chrome', 'User Data'),
          firefox: p.join(roaming, 'Mozilla', 'Firefox'),
          environment: {'LOCALAPPDATA': local, 'APPDATA': roaming},
        );
      }
      if (Platform.isMacOS) {
        final support = p.join(home, 'Library', 'Application Support');
        return (
          chrome: p.join(support, 'Google', 'Chrome'),
          firefox: p.join(support, 'Firefox'),
          environment: const {},
        );
      }
      final config = p.join(home, 'config');
      return (
        chrome: p.join(config, 'google-chrome'),
        firefox: p.join(home, '.mozilla', 'firefox'),
        environment: {'XDG_CONFIG_HOME': config},
      );
    }

    test('Chrome has one in each folder with bookmarks or history', () {
      final at = places();
      write(p.join(at.chrome, 'Default', 'Bookmarks'), '{}');
      write(p.join(at.chrome, 'Profile 2', 'History'), '');
      write(p.join(at.chrome, 'System Profile', 'Preferences'), '{}');
      write(p.join(at.chrome, 'Local State'), '{}');

      final profiles = findBrowserProfiles(
        home: temp.path,
        environment: at.environment,
      );

      expect(profiles, [
        BrowserProfile(
          'Google Chrome',
          p.join(at.chrome, 'Default'),
          BrowserFamily.chrome,
        ),
        BrowserProfile(
          'Google Chrome',
          p.join(at.chrome, 'Profile 2'),
          BrowserFamily.chrome,
        ),
      ]);
      expect(profiles.first.bookmarksFile, endsWith('Bookmarks'));
      expect(profiles.first.historyFile, endsWith('History'));
    });

    test('Firefox has those profiles.ini names that have places', () {
      final at = places();
      final elsewhere = p.join(temp.path, 'elsewhere');
      write(p.join(at.firefox, 'Profiles', 'a.default', 'places.sqlite'), '');
      write(p.join(at.firefox, 'Profiles', 'b.empty', 'prefs.js'), '');
      write(p.join(elsewhere, 'places.sqlite'), '');
      write(
        p.join(at.firefox, 'profiles.ini'),
        '[General]\n'
        'StartWithLastProfile=1\n'
        '\n'
        '[Profile0]\n'
        'Name=default\n'
        'IsRelative=1\n'
        'Path=Profiles/a.default\n'
        '\n'
        '[Profile1]\n'
        'Path=Profiles/b.empty\n'
        '\n'
        '[Profile2]\n'
        'IsRelative=0\n'
        'Path=$elsewhere\n'
        '\n'
        '[Install4F96D1932A9F858E]\n'
        'Default=Profiles/a.default\n',
      );

      final profiles = findBrowserProfiles(
        home: temp.path,
        environment: at.environment,
      );

      expect(profiles.map((profile) => profile.folder).toSet(), {
        p.join(at.firefox, 'Profiles', 'a.default'),
        elsewhere,
      });
      expect(
        profiles.every((profile) => profile.family == BrowserFamily.firefox),
        isTrue,
      );
      expect(profiles.first.bookmarksFile, profiles.first.historyFile);
    });

    test('none are found where no browser is', () {
      expect(
        findBrowserProfiles(home: temp.path, environment: places().environment),
        isEmpty,
      );
    });
  });

  group('databases', () {
    final sqlite = Sqlite.system;
    final skip = sqlite == null ? 'This OS has no SQLite to read with' : null;

    void run(String file, List<String> statements) {
      for (final statement in statements) {
        sqlite!.query(file, statement, create: true);
      }
    }

    /// Microseconds from the start of 1601, as Chrome counts.
    int chromeTime(DateTime time) =>
        time.microsecondsSinceEpoch + 11644473600000000;

    test('Chrome history is read, the latest first', () {
      final file = p.join(temp.path, 'History');
      run(file, [
        _chromeUrls,
        "INSERT INTO urls VALUES (1, 'https://old.example/', 'Old', 1, "
            '${chromeTime(DateTime(2026, 1, 1))}, 0)',
        "INSERT INTO urls VALUES (2, 'https://new.example/', '', 3, "
            '${chromeTime(DateTime(2026, 12, 1))}, 0)',
        "INSERT INTO urls VALUES (3, 'https://hidden.example/', 'Hidden', 1, "
            '${chromeTime(DateTime(2026, 12, 2))}, 1)',
        "INSERT INTO urls VALUES (4, 'chrome://settings/', 'Settings', 1, "
            '${chromeTime(DateTime(2026, 12, 3))}, 0)',
      ]);

      final read = readBrowserFile(
        BrowserFamily.chrome,
        file,
        bookmarks: true,
        history: true,
        sqlite: sqlite,
      );

      expect(
        [for (final page in read!.history) (page.title, page.visited)],
        [
          ('https://new.example/', DateTime(2026, 12, 1)),
          ('Old', DateTime(2026, 1, 1)),
        ],
      );
      expect(read.bookmarks, isEmpty);
      // Read from a copy: nothing is left beside the browser's file.
      expect(temp.listSync().map((entry) => p.basename(entry.path)), [
        'History',
      ]);
    }, skip: skip);

    test('Firefox bookmarks and history come from places', () {
      final file = p.join(temp.path, 'places.sqlite');
      run(file, [
        'CREATE TABLE moz_places (id INTEGER PRIMARY KEY, url TEXT, '
            'title TEXT, hidden INTEGER, last_visit_date INTEGER)',
        'CREATE TABLE moz_bookmarks (id INTEGER PRIMARY KEY, type INTEGER, '
            'fk INTEGER, title TEXT)',
        "INSERT INTO moz_places VALUES (1, 'https://mozilla.org/', "
            "'Mozilla', 0, ${DateTime(2026, 12, 5).microsecondsSinceEpoch})",
        "INSERT INTO moz_places VALUES (2, 'https://unvisited.example/', "
            "'Unvisited', 0, NULL)",
        "INSERT INTO moz_places VALUES (3, 'place:sort=8', NULL, 0, NULL)",
        "INSERT INTO moz_bookmarks VALUES (1, 2, NULL, 'Toolbar')",
        "INSERT INTO moz_bookmarks VALUES (2, 1, 2, 'Read later')",
        'INSERT INTO moz_bookmarks VALUES (3, 1, 1, NULL)',
        "INSERT INTO moz_bookmarks VALUES (4, 1, 3, 'Recent')",
      ]);

      final read = readBrowserFile(
        BrowserFamily.firefox,
        file,
        bookmarks: true,
        history: true,
        sqlite: sqlite,
      );

      expect(
        [for (final page in read!.bookmarks) (page.title, page.url)],
        [
          ('Read later', 'https://unvisited.example/'),
          ('https://mozilla.org/', 'https://mozilla.org/'),
        ],
      );
      expect([for (final page in read.history) page.title], ['Mozilla']);
      expect(
        readBrowserFile(
          BrowserFamily.firefox,
          file,
          bookmarks: true,
          history: false,
          sqlite: sqlite,
        )!.history,
        isEmpty,
      );
    }, skip: skip);

    test('a file that is not a database cannot be read', () {
      final file = write(p.join(temp.path, 'History'), 'not a database');

      final read = readBrowserFile(
        BrowserFamily.chrome,
        file.path,
        bookmarks: true,
        history: true,
        sqlite: sqlite,
      );

      expect(read, isNull);
    }, skip: skip);

    test('a file that is not there cannot be read', () {
      final read = readBrowserFile(
        BrowserFamily.firefox,
        p.join(temp.path, 'places.sqlite'),
        bookmarks: true,
        history: true,
        sqlite: sqlite,
      );

      expect(read, isNull);
    }, skip: skip);

    test('an empty history is read as empty, not as a failure', () {
      final file = p.join(temp.path, 'History');
      run(file, [_chromeUrls]);

      final read = readBrowserFile(
        BrowserFamily.chrome,
        file,
        bookmarks: true,
        history: true,
        sqlite: sqlite,
      );

      expect(read, isNotNull);
      expect(read!.history, isEmpty);
    }, skip: skip);

    /// The browser's connection, held open as it is while it runs.
    SqliteWriter browser(String file) {
      final writer = SqliteWriter.open(file)!;
      addTearDown(writer.close);
      return writer;
    }

    test('visits still in the write-ahead log are read', () {
      final file = p.join(temp.path, 'History');
      browser(file).run(
        'PRAGMA journal_mode = WAL; $_chromeUrls; '
        "INSERT INTO urls VALUES (1, 'https://new.example/', 'New', 1, "
        '${chromeTime(DateTime(2026, 12, 1))}, 0);',
      );
      // Not yet folded into the file, as while the browser runs.
      expect(File('$file-wal').lengthSync(), greaterThan(0));

      final read = readBrowserFile(
        BrowserFamily.chrome,
        file,
        bookmarks: true,
        history: true,
        sqlite: sqlite,
      );

      expect([for (final page in read!.history) page.title], ['New']);
      expect(temp.listSync().map((entry) => p.basename(entry.path)).toSet(), {
        'History',
        'History-wal',
        'History-shm',
      });
    }, skip: skip);

    test('a change the browser is part way through is not read', () {
      final file = p.join(temp.path, 'History');
      final writer = browser(file)
        ..run(
          '$_chromeUrls; '
          'WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n '
          'WHERE i < 3000) INSERT INTO urls SELECT i, '
          "'https://page.example/' || i, 'Kept', 1, "
          '${chromeTime(DateTime(2026, 12, 1))} + i, 0 FROM n;',
        );
      // A change too big for the cache spills into the file itself,
      // with the pages it replaced in the journal.
      writer.run(
        'PRAGMA cache_size = 10; BEGIN; '
        "UPDATE urls SET title = 'Half written';",
      );
      expect(File('$file-journal').existsSync(), isTrue);

      final read = readBrowserFile(
        BrowserFamily.chrome,
        file,
        bookmarks: true,
        history: true,
        sqlite: sqlite,
      );

      expect(read!.history, hasLength(historyLimit));
      expect({for (final page in read.history) page.title}, {'Kept'});
      writer.run('ROLLBACK;');
    }, skip: skip);

    test('a file changes when its write-ahead log does', () {
      final file = File(p.join(temp.path, 'places.sqlite'))
        ..writeAsStringSync('')
        ..setLastModifiedSync(DateTime(2026, 12, 1));
      expect(lastChanged(file.path), DateTime(2026, 12, 1));

      File('${file.path}-wal')
        ..writeAsStringSync('')
        ..setLastModifiedSync(DateTime(2026, 12, 2));

      expect(lastChanged(file.path), DateTime(2026, 12, 2));
      expect(lastChanged(p.join(temp.path, 'History')), isNull);
    });
  });

  group('the source', () {
    const chrome = BrowserProfile('Chrome', 'chrome', BrowserFamily.chrome);
    const firefox = BrowserProfile('Firefox', 'firefox', BrowserFamily.firefox);
    late Map<String, PagesRead> files;
    late DateTime changed;
    late List<String> reads;
    late Set<String> failing;
    late BrowsersSource source;

    setUp(() {
      changed = DateTime(2026);
      reads = [];
      failing = {};
      files = {
        chrome.bookmarksFile: (
          bookmarks: [
            page('GitHub', 'https://github.com/'),
            page('Flutter docs', 'https://docs.flutter.dev/'),
          ],
          history: const [],
        ),
        chrome.historyFile: (
          bookmarks: const [],
          history: [
            page('Pull requests', 'https://github.com/pulls', 20),
            page('Weather', 'https://weather.example/', 22),
          ],
        ),
        firefox.historyFile: (
          bookmarks: [page('GitHub too', 'https://github.com/')],
          history: [
            page('Pull requests', 'https://github.com/pulls', 23),
            page('Recipes', 'https://food.example/soup', 21),
          ],
        ),
      };
      source = BrowsersSource(
        () => [chrome, firefox],
        read: (family, file, {required bookmarks, required history}) async {
          reads.add(file);
          if (failing.contains(file)) return null;
          final pages = files[file]!;
          return (
            bookmarks: bookmarks ? pages.bookmarks : <BrowserPage>[],
            history: history ? pages.history : <BrowserPage>[],
          );
        },
        changed: (file) => files.containsKey(file) ? changed : null,
      );
    });

    List<String> titles(String query) => [
      for (final result in source.search(query)) result.title,
    ];

    test('finds bookmarks by title, each address once', () async {
      await source.read();

      final found = source.search('github');

      expect(found.map((result) => result.title), ['GitHub']);
      expect(found.single.kind, ResultKind.bookmark);
      expect(found.single.subtitle, 'github.com/');
      expect(found.single.highlights, [0, 1, 2, 3, 4, 5]);
      final open = found.single.action as OpenUrl;
      expect(open.url, 'https://github.com/');
      expect((found.single.more.single as CopyText).text, open.url);
    });

    test('finds a bookmark by its address too, lighting nothing', () async {
      await source.read();

      final found = source.search('flutter.dev').single;

      expect(found.title, 'Flutter docs');
      expect(found.highlights, isEmpty);
    });

    test('one letter finds no bookmark, nor does history alone', () async {
      await source.read();

      expect(source.search('g'), isEmpty);
      expect(source.search('weather'), isEmpty);
    });

    test('lists history under its keyword, the latest first', () async {
      await source.read();

      final listed = source.search('h ');

      expect(listed.map((result) => result.title), [
        'Pull requests',
        'Weather',
        'Recipes',
      ]);
      expect(listed.every((result) => result.exclusive), isTrue);
      expect(listed.every((result) => !result.remembered), isTrue);
      expect(listed.first.kind, ResultKind.history);
      expect(listed.first.score, greaterThan(listed.last.score));
    });

    test('history is found by words in the title or address', () async {
      await source.read();

      expect(titles('h pull'), ['Pull requests']);
      expect(titles('h soup'), ['Recipes']);
      expect(titles('h github pull'), ['Pull requests']);
      expect(source.search('h pull').single.highlights, [0, 1, 2, 3]);
    });

    test('says so when no page has the words', () async {
      await source.read();

      final none = source.search('h zebra').single;

      expect(none.title, 'No page in your history has “zebra”');
      expect(none.action, isA<NoAction>());
      expect(none.exclusive, isTrue);
    });

    test('says so when there is no history', () async {
      files.clear();
      await source.read();

      expect(titles('h '), ['No browser history was found']);
    });

    test('lists no more than fifty', () async {
      files[chrome.historyFile] = (
        bookmarks: const [],
        history: [
          for (var i = 0; i < 80; i++) page('Page $i', 'https://e.example/$i'),
        ],
      );
      await source.read();

      expect(source.search('h page'), hasLength(BrowsersSource.listed));
    });

    test('shows the best few of many bookmarks', () async {
      files[chrome.bookmarksFile] = (
        bookmarks: [
          for (var i = 0; i < 20; i++)
            page('Report $i', 'https://reports.example/$i'),
        ],
        history: const [],
      );
      await source.read();

      expect(source.search('report'), hasLength(BrowsersSource.shown));
    });

    test('answers to a keyword the user chose', () async {
      await source.read();
      source.keyword = 'hi';

      expect(titles('hi weather'), ['Weather']);
      expect(source.search('h weather'), isEmpty);
    });

    test('reads again only the files that changed', () async {
      await source.read();
      expect(reads, hasLength(3));

      await source.read();
      expect(reads, hasLength(3));

      changed = DateTime(2027);
      files[chrome.bookmarksFile] = (
        bookmarks: [page('Maps', 'https://maps.example/')],
        history: const [],
      );
      await source.read();

      expect(reads, hasLength(6));
      expect(titles('maps'), ['Maps']);
      expect(titles('flutter'), isEmpty);
    });

    test('a file that cannot be read keeps what it gave, '
        'and is read again next time', () async {
      await source.read();
      expect(titles('h weather'), ['Weather']);

      // Changed, then locked as it is read.
      changed = DateTime(2027);
      failing.add(chrome.historyFile);
      await source.read();
      expect(titles('h weather'), ['Weather']);

      // The lock gone, it is read again though its time is the same.
      failing.clear();
      files[chrome.historyFile] = (
        bookmarks: const [],
        history: [page('Maps', 'https://maps.example/', 24)],
      );
      await source.read();
      expect(titles('h weather'), isNot(contains('Weather')));
      expect(titles('h maps'), ['Maps']);
    });

    test('a file that cannot be read at first is read again', () async {
      failing.add(chrome.historyFile);
      await source.read();
      expect(titles('h weather'), isNot(contains('Weather')));

      failing.clear();
      await source.read();
      expect(titles('h weather'), ['Weather']);
    });

    test('refresh reads nothing, so launch need not wait', () async {
      await source.refresh();

      expect(reads, isEmpty);
    });

    test('forgets a profile that is gone', () async {
      await source.read();

      files.remove(firefox.historyFile);
      await source.read();

      expect(titles('h '), ['Weather', 'Pull requests']);
      expect(titles('github').single, 'GitHub');
    });

    test('turned off, reads and finds nothing', () async {
      source
        ..bookmarks = false
        ..history = false;
      await source.read();

      expect(reads, isEmpty);
      expect(source.search('github'), isEmpty);
      expect(source.search('h '), isEmpty);
      expect(source.readAsAsked, isTrue);
    });

    test('without history, its files are not read', () async {
      source.history = false;
      await source.read();

      expect(reads, [chrome.bookmarksFile, firefox.historyFile]);
      expect(source.search('h '), isEmpty);
      expect(titles('github'), ['GitHub']);

      source.history = true;
      expect(source.readAsAsked, isFalse);
      await source.read();
      expect(titles('h weather'), ['Weather']);
    });
  });

  group('in the bar', () {
    late Fakes fakes;
    late ProviderContainer container;
    late DateTime now;
    const shown = BarShown(nativeMs: 0, tookFocus: true);
    const chrome = BrowserProfile('Chrome', 'chrome', BrowserFamily.chrome);

    BarState state() => container.read(barControllerProvider);
    BarController controller() =>
        container.read(barControllerProvider.notifier);

    Future<void> start({Settings settings = const Settings()}) async {
      now = DateTime(2026, 12, 25, 9);
      fakes = Fakes(apps: ['GitHub Desktop'], now: () => now)
        ..settings.write(settings.copyWith(webOffer: false))
        ..browserProfiles.add(chrome)
        ..browserFiles[chrome.bookmarksFile] = (
          bookmarks: [page('GitHub', 'https://github.com/')],
          history: const [],
        )
        ..browserFiles[chrome.historyFile] = (
          bookmarks: const [],
          history: [page('Weather', 'https://weather.example/', 24)],
        );
      container = ProviderContainer(overrides: fakes.overrides);
      addTearDown(container.dispose);
      await controller().start();
    }

    test('the apps are shown without waiting for the browsers', () async {
      now = DateTime(2026, 12, 25, 9);
      fakes = Fakes(apps: ['GitHub Desktop'], now: () => now)
        ..browserProfiles.add(chrome)
        ..browserFiles[chrome.bookmarksFile] = (
          bookmarks: [page('GitHub', 'https://github.com/')],
          history: const [],
        )
        ..browserHold = Completer<void>();
      container = ProviderContainer(overrides: fakes.overrides);
      addTearDown(container.dispose);

      final started = controller().start();
      await pumpEventQueue();
      expect(state().indexing, isFalse);
      controller().setQuery('github');
      expect(state().results.map((result) => result.kind), [ResultKind.app]);
      expect(fakes.browserReads, 1);

      fakes.browserHold!.complete();
      await started;
      controller().setQuery('github');
      expect(state().results.map((result) => result.kind), [
        ResultKind.app,
        ResultKind.bookmark,
      ]);
    });

    test('a bookmark comes after the app, under its heading', () async {
      await start();

      controller().setQuery('github');

      expect(
        [for (final section in state().sections) section.title],
        ['Apps', 'Bookmarks'],
      );
    });

    test('Enter on a bookmark opens its address', () async {
      await start();
      controller().setQuery('github');
      controller().move(1);

      await controller().openSelected();

      expect(fakes.opener.opened, ['https://github.com/']);
    });

    test('"Browser History" is found by name and lists it', () async {
      await start();
      controller().setQuery('browser hist');
      expect(state().results.first.title, 'Browser History');

      await controller().openSelected();

      expect(state().query, 'h ');
      expect(state().results.single.title, 'Weather');
    });

    test('the files are read at launch, and again a minute on', () async {
      await start();
      expect(fakes.browserReads, 2);

      fakes.browserFilesChanged = DateTime(2027);
      fakes.window.emit(shown);
      await pumpEventQueue();
      expect(fakes.browserReads, 2);

      now = now.add(const Duration(minutes: 2));
      fakes.window.emit(shown);
      await pumpEventQueue();
      expect(fakes.browserReads, 4);
    });

    test('turned on in Settings, they are read as the bar comes up', () async {
      await start(settings: const Settings(browserHistory: false));
      expect(fakes.browserReads, 1);
      controller().setQuery('h ');
      expect(state().results.where((r) => r.kind == ResultKind.history), []);

      container.read(settingsProvider.notifier).setBrowserHistory(true);
      fakes.window.emit(shown);
      await pumpEventQueue();

      // Asked for more, each file is read afresh.
      expect(fakes.browserReads, 3);
      controller().setQuery('h ');
      expect(state().results.single.title, 'Weather');
    });

    test('turned off, no bookmark is found', () async {
      await start(settings: const Settings(bookmarks: false));

      controller().setQuery('github');

      expect(state().results.map((result) => result.kind), [ResultKind.app]);
    });

    test('Settings keep both choices', () {
      const settings = Settings(bookmarks: false, browserHistory: false);

      final read = Settings.fromJson(
        jsonDecode(jsonEncode(settings.toJson())) as Map<String, Object?>,
      );

      expect((read.bookmarks, read.browserHistory), (false, false));
      expect(
        (const Settings().bookmarks, const Settings().browserHistory),
        (true, true),
      );
    });

    test('the history keyword can be changed', () {
      const keywords = Keywords();
      expect(keywords[Keyword.history], 'h');
      expect(keywords.problem(Keyword.notes, 'h'), contains('browser history'));
      expect(keywords.change(Keyword.history, 'hi')[Keyword.history], 'hi');
    });

    Settings reread(Map<String, Object?> json) =>
        Settings.fromJson(jsonDecode(jsonEncode(json)) as Map<String, Object?>);

    test('a web search the user had on h keeps it', () async {
      final saved = reread({
        ...const Settings().toJson(),
        'webSearches': [
          const WebSearch(
            name: 'Hoogle',
            keyword: 'h',
            url: 'https://hoogle.example/?q={query}',
          ).toJson(),
        ],
      });
      expect(saved.keywords[Keyword.history], 'hi');
      // Kept, so it does not move again.
      expect(reread(saved.toJson()).keywords[Keyword.history], 'hi');

      await start(settings: saved);
      controller().setQuery('h foo');
      expect(state().results.first.title, contains('Hoogle'));
      controller().setQuery('hi weather');
      expect(state().results.single.title, 'Weather');
    });

    test('a list the user moved to h keeps it', () {
      final saved = reread({
        ...const Settings().toJson(),
        'keywords': {'notes': 'h'},
      });
      expect(saved.keywords[Keyword.notes], 'h');
      expect(saved.keywords[Keyword.history], 'hi');

      final both = reread({
        ...const Settings().toJson(),
        'keywords': {'notes': 'h', 'windows': 'hi'},
      });
      expect(
        (both.keywords[Keyword.windows], both.keywords[Keyword.history]),
        ('hi', 'hist'),
      );
    });

    test('with h free, history has it', () {
      final saved = reread(const Settings().toJson());

      expect(saved.keywords[Keyword.history], 'h');
      expect(saved.keywords.isStandard, isTrue);
    });
  });

  test('the profiles provider finds none until the app says where', () {
    final container = ProviderContainer(
      overrides: [
        userFoldersProvider.overrideWithValue(
          const UserFolders(home: '/nowhere', usual: []),
        ),
      ],
    );
    addTearDown(container.dispose);

    expect(container.read(browserProfilesProvider)(), isEmpty);
  });
}

const _chromeUrls =
    'CREATE TABLE urls (id INTEGER PRIMARY KEY, url TEXT, title TEXT, '
    'visit_count INTEGER, last_visit_time INTEGER, hidden INTEGER)';
