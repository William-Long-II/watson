import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/files/file_catalog.dart';
import 'package:watson/files/files_source.dart';
import 'package:watson/files/folder_watch.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/settings.dart';

import '../support/fakes.dart';

void main() {
  const docs = 'C:\\Users\\sam\\Documents';
  const desktop = 'C:\\Users\\sam\\Desktop';
  const menu = 'C:\\menu';

  test(
    'depthUnder counts folders down from a chosen one',
    testOn: 'windows',
    () {
      const roots = [docs];
      expect(depthUnder('$docs\\a.txt', roots), 1);
      expect(depthUnder('$docs\\Work\\2026\\a.txt', roots), 3);
      // Case is the disk's business, not a reason to miss it.
      expect(depthUnder('c:\\users\\SAM\\documents\\a.txt', roots), 1);
      // Its own name is judged by who knows what it is.
      expect(depthUnder('$docs\\.git', roots), 1);

      expect(depthUnder('$docs\\.git\\index', roots), isNull);
      expect(depthUnder('$docs\\web\\node_modules\\x\\y.js', roots), isNull);
      expect(depthUnder('$docs\\1\\2\\3\\4\\5\\6\\a.txt', roots), isNull);
      expect(depthUnder('C:\\Users\\sam\\Documents2\\a.txt', roots), isNull);
      expect(depthUnder('D:\\a.txt', roots), isNull);
      expect(depthUnder(docs, roots), isNull);
    },
  );

  test(
    'depthUnder takes the nearest of folders one inside another',
    testOn: 'windows',
    () {
      expect(depthUnder('$docs\\Work\\a.txt', [docs, '$docs\\Work']), 1);
      expect(depthUnder('C:\\a.txt', ['C:\\']), 1);
    },
  );

  group('on disk', () {
    late Directory root;

    setUp(() {
      root = Directory.systemTemp.createTempSync('watson-index');
      addTearDown(() => root.deleteSync(recursive: true));
    });

    String at(String path) => '${root.path}\\$path';
    void file(String path) => File(at(path)).createSync(recursive: true);
    List<String> paths(List<FileEntry> found) =>
        [for (final entry in found) entry.path.substring(root.path.length + 1)]
          ..sort();

    test('lookAt finds what is at a path, and in it', testOn: 'windows', () {
      file('new.txt');
      file('Unzipped\\a.txt');
      file('Unzipped\\deep\\b.txt');
      file('Unzipped\\.hidden\\c.txt');
      file('shortcut.lnk');
      file('.git\\index');

      final found = lookAt(
        [
          at('new.txt'),
          at('Unzipped'),
          at('shortcut.lnk'),
          at('.git\\index'),
          at('gone.txt'),
        ],
        [root.path],
      );

      expect(paths(found), [
        'Unzipped',
        'Unzipped\\a.txt',
        'Unzipped\\deep',
        'Unzipped\\deep\\b.txt',
        'new.txt',
      ]);
      expect(found.firstWhere((e) => e.name == 'Unzipped').isFolder, isTrue);
    });

    test('lookAt goes no deeper than a walk would', testOn: 'windows', () {
      file('1\\2\\3\\4\\5\\6\\7.txt');

      final found = lookAt([at('1\\2\\3\\4')], [root.path]);

      expect(paths(found), ['1\\2\\3\\4', '1\\2\\3\\4\\5', '1\\2\\3\\4\\5\\6']);
    });

    test('what a walk found is kept and read back', testOn: 'windows', () {
      file('one.txt');
      file('Work\\two.txt');
      // Outside the folders, as the real one is, so it is not found too.
      final beside = Directory.systemTemp.createTempSync('watson-kept');
      addTearDown(() => beside.deleteSync(recursive: true));
      final kept = File('${beside.path}\\index');
      final found = walkFolders([root.path]);

      writeFileIndex(kept, [root.path], found);
      final read = readFileIndex(kept, [root.path])!;

      expect(paths(read), paths(found));
      expect(
        [
          for (final e in read)
            if (e.isFolder) e.name,
        ],
        ['Work'],
      );
      // Kept for these folders and no others.
      expect(readFileIndex(kept, [root.path, 'D:\\']), isNull);
      expect(readFileIndex(kept, ['D:\\']), isNull);
    });

    test('a kept index that cannot be read is nothing', () {
      final kept = File(at('index'));
      expect(readFileIndex(kept, [root.path]), isNull);
      kept.writeAsStringSync('not an index');
      expect(readFileIndex(kept, [root.path]), isNull);
      kept.writeAsStringSync('watson-files 1\nR${root.path}\nfa.txt\n');
      expect(readFileIndex(kept, [root.path]), isNull);
    });

    test(
      'the catalog keeps a scan, recalls it and forgets it',
      testOn: 'windows',
      () async {
        file('docs\\one.txt');
        final kept = File(at('kept\\files.txt'));
        final catalog = DiskFileCatalog(kept: kept);
        final folders = [at('docs')];
        expect(await catalog.recall(folders), isNull);

        await catalog.scan(folders);

        expect(
          [for (final e in (await catalog.recall(folders))!) e.name],
          ['one.txt'],
        );
        catalog.forget();
        expect(kept.existsSync(), isFalse);
        expect(await catalog.recall(folders), isNull);
      },
    );

    test('a folder is watched for what comes and goes below it', () async {
      Directory(at('sub')).createSync();
      final seen = <String>[];
      final watch = watchOnDisk(root.path, recursive: true)!.listen(
        (event) => seen.add(
          '${event.created ? '+' : '-'}'
          '${event.path.substring(root.path.length + 1)}',
        ),
      );
      addTearDown(watch.cancel);
      await Future<void>.delayed(const Duration(milliseconds: 200));

      file('sub\\a.txt');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      File(at('sub\\a.txt')).renameSync(at('sub\\b.txt'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      File(at('sub\\b.txt')).deleteSync();
      await Future<void>.delayed(const Duration(milliseconds: 500));

      expect(seen, containsAllInOrder(['+sub\\a.txt', '-sub\\b.txt']));
      expect(seen, contains('-sub\\a.txt'));
      expect(seen, contains('+sub\\b.txt'));
      expect(watchOnDisk(at('missing'), recursive: true), isNull);
    }, skip: !Platform.isWindows);
  });

  group('FolderWatch', () {
    test('hands on what happened a little later, all at once', () {
      FakeAsync().run((async) {
        final folders = FakeFolders()..watchable = null;
        final batches = <List<String>>[];
        final watch = FolderWatch(
          folders.watch,
          recursive: true,
          wanted: (event) => !event.path.endsWith('.tmp'),
          onEvents: (events) => batches.add([for (final e in events) e.path]),
        )..watch(const ['A', 'B']);
        expect(watch.whole, isTrue);

        folders.created('A', 'A\\1');
        folders.created('B', 'B\\2.tmp');
        folders.removed('B', 'B\\3');
        async.elapse(const Duration(milliseconds: 900));
        expect(batches, isEmpty);
        async.elapse(const Duration(milliseconds: 200));
        expect(batches, [
          ['A\\1', 'B\\3'],
        ]);

        // Nothing wanted, nothing said.
        folders.created('A', 'A\\4.tmp');
        async.elapse(const Duration(seconds: 2));
        expect(batches, hasLength(1));

        watch.stop();
        expect(folders.watched, isEmpty);
      });
    });

    test('a flood is cut short, which says to look for oneself', () {
      FakeAsync().run((async) {
        final folders = FakeFolders()..watchable = null;
        final sizes = <int>[];
        FolderWatch(
          folders.watch,
          recursive: true,
          onEvents: (events) => sizes.add(events.length),
        ).watch(const ['A']);

        for (var i = 0; i < FolderWatch.most * 3; i++) {
          folders.created('A', 'A\\$i');
        }
        async.elapse(const Duration(seconds: 2));

        expect(sizes, [FolderWatch.most + 1]);
      });
    });

    test('is not whole when a folder cannot be watched, or is lost', () {
      FakeAsync().run((async) {
        final folders = FakeFolders()..watchable = {'A'};
        final watch = FolderWatch(
          folders.watch,
          recursive: true,
          onEvents: (_) {},
        )..watch(const ['A', 'B']);
        expect(watch.whole, isFalse);

        watch.watch(const ['A']);
        expect(watch.whole, isTrue);
        folders.fail('A');
        async.flushMicrotasks();
        expect(watch.whole, isFalse);

        watch.watch(const []);
        expect(watch.whole, isFalse);
      });
    });
  });

  group('FilesSource', () {
    late FakeFileCatalog catalog;
    late FilesSource source;

    Future<void> fill(List<String> paths) async {
      catalog = FakeFileCatalog()..files = paths;
      source = FilesSource(catalog);
      await source.scan(const [docs]);
    }

    List<String> titles() =>
        [for (final result in source.search('f txt')) result.title]..sort();

    test('a new file is taken in without a scan', () async {
      await fill(['$docs\\one.txt']);
      catalog.files = ['$docs\\one.txt', '$docs\\two.txt'];

      await source.change(
        const [FolderEvent('$docs\\two.txt', created: true)],
        const [docs],
      );

      expect(titles(), ['one.txt', 'two.txt']);
      expect(catalog.scans, hasLength(1));
      expect(catalog.looks, [
        ['$docs\\two.txt'],
      ]);
    });

    test(
      'a file removed is forgotten, and a folder with all in it',
      testOn: 'windows',
      () async {
        await fill([
          '$docs\\one.txt',
          '$docs\\Work\\',
          '$docs\\Work\\two.txt',
          '$docs\\Work\\Old\\three.txt',
          '$docs\\Workshop\\four.txt',
        ]);

        await source.change(
          const [
            FolderEvent('$docs\\one.txt', created: false),
            FolderEvent('C:\\Users\\Sam\\documents\\WORK', created: false),
          ],
          const [docs],
        );

        expect(titles(), ['four.txt']);
        expect(source.count, 1);
        expect(catalog.looks, isEmpty);
      },
    );

    test(
      'a file given another name is found by the new one',
      testOn: 'windows',
      () async {
        await fill(['$docs\\draft.txt']);
        catalog.files = ['$docs\\final.txt'];

        await source.change(
          const [
            FolderEvent('$docs\\draft.txt', created: false),
            FolderEvent('$docs\\final.txt', created: true),
          ],
          const [docs],
        );

        expect(titles(), ['final.txt']);
      },
    );

    test(
      'a file told of twice, or saved over, is listed once',
      testOn: 'windows',
      () async {
        await fill(['$docs\\one.txt']);
        catalog.files = ['$docs\\one.txt', '$docs\\New\\', '$docs\\New\\a.txt'];

        await source.change(
          const [
            FolderEvent('$docs\\one.txt', created: false),
            FolderEvent('$docs\\one.txt', created: true),
            FolderEvent('$docs\\New', created: true),
            FolderEvent('$docs\\New\\a.txt', created: true),
          ],
          const [docs],
        );

        expect(titles(), ['a.txt', 'one.txt']);
        expect(source.count, 3);
      },
    );

    test('a scan begun meanwhile has the say', () async {
      await fill(['$docs\\one.txt']);
      catalog.files = ['$docs\\one.txt', '$docs\\two.txt'];

      final change = source.change(
        const [FolderEvent('$docs\\one.txt', created: false)],
        const [docs],
      );
      await Future.wait([
        change,
        source.scan(const [docs]),
      ]);

      expect(titles(), ['one.txt', 'two.txt']);
    });

    test('what was kept is known until the first scan is back', () async {
      catalog = FakeFileCatalog()
        ..kept = ['$docs\\old.txt']
        ..files = ['$docs\\new.txt'];
      source = FilesSource(catalog);

      await source.recall(const [docs]);
      expect(titles(), ['old.txt']);

      await source.scan(const [docs]);
      expect(titles(), ['new.txt']);
      // Too late to be of use now.
      await source.recall(const [docs]);
      expect(titles(), ['new.txt']);
    });

    test('with no folders, what was kept is thrown away', () async {
      await fill(['$docs\\one.txt']);
      expect(catalog.forgotten, 0);

      await source.scan(const []);

      expect(catalog.forgotten, 1);
      expect(source.count, 0);
    });
  });

  group('in the bar', () {
    late Fakes fakes;
    late ProviderContainer container;
    late DateTime now;

    BarState state() => container.read(barControllerProvider);
    BarController controller() =>
        container.read(barControllerProvider.notifier);
    List<String> titles() => [for (final r in state().results) r.title];

    /// Runs [body] with a clock it moves itself, Watson started and
    /// every folder watchable unless [watchable] says which.
    void run(
      void Function(FakeAsync async) body, {
      Set<String>? watchable,
      Settings settings = const Settings(),
    }) {
      FakeAsync().run((async) {
        now = DateTime(2026, 3, 7, 9);
        fakes = Fakes(apps: ['Notepad'], now: () => now)
          ..settings.write(settings.copyWith(webOffer: false))
          ..files.files = ['$docs\\notes.txt']
          ..catalog.folders = const [menu]
          ..watching.watchable = watchable;
        container = ProviderContainer(overrides: fakes.overrides);
        unawaited(controller().start());
        async.flushMicrotasks();
        body(async);
        container.dispose();
      });
    }

    void pass(FakeAsync async, Duration time) {
      now = now.add(time);
      async.elapse(time);
    }

    void open(FakeAsync async) {
      fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
      async.flushMicrotasks();
    }

    test('an app installed is found without Watson being restarted', () {
      run((async) {
        expect(state().appCount, 1);
        fakes.catalog.names = ['Notepad', 'Paint'];
        fakes.watching.created(menu, '$menu\\Paint.lnk');
        pass(async, const Duration(seconds: 2));

        expect(state().appCount, 2);
        controller().setQuery('paint');
        expect(titles(), contains('Paint'));
        expect(fakes.icons.asked.last, contains('C:\\apps\\Paint.lnk'));
      });
    });

    test('a list on screen takes in what was just found', () {
      run((async) {
        open(async);
        controller().setQuery('paint');
        expect(titles(), isNot(contains('Paint')));

        fakes.catalog.names = ['Notepad', 'Paint'];
        fakes.watching.created(menu, '$menu\\Paint.lnk');
        pass(async, const Duration(seconds: 2));

        expect(titles(), contains('Paint'));
      });
    });

    test(
      'a file saved is found without a look through the folders',
      testOn: 'windows',
      () {
        run((async) {
          fakes.files.files = ['$docs\\notes.txt', '$docs\\budget.xlsx'];
          fakes.watching.created(docs, '$docs\\budget.xlsx');
          pass(async, const Duration(seconds: 2));

          expect(state().fileCount, 2);
          expect(fakes.files.scans, hasLength(1));
          controller().setQuery('budget');
          expect(titles(), ['budget.xlsx']);

          fakes.files.files = ['$docs\\notes.txt'];
          fakes.watching.removed(docs, '$docs\\budget.xlsx');
          pass(async, const Duration(seconds: 2));

          expect(state().fileCount, 1);
          expect(fakes.files.scans, hasLength(1));
        });
      },
    );

    test('what a walk would not reach is not looked at', () {
      run((async) {
        fakes.watching.created(docs, '$docs\\.git\\index.lock');
        fakes.watching.removed(docs, '$docs\\.git\\index.lock');
        pass(async, const Duration(seconds: 2));

        expect(fakes.files.looks, isEmpty);
        expect(fakes.files.scans, hasLength(1));
      });
    });

    test('folders that are watched are not read as the bar opens', () {
      run((async) {
        expect(fakes.watching.watched, [menu, docs, desktop]);
        pass(async, const Duration(minutes: 6));
        open(async);

        expect(fakes.files.scans, hasLength(1));
        expect(fakes.catalog.scans, 1);
      });
    });

    test('those that cannot be watched are, apps and files alike', () {
      run((async) {
        pass(async, const Duration(minutes: 4));
        open(async);
        expect(fakes.files.scans, hasLength(1));
        expect(fakes.catalog.scans, 1);

        pass(async, const Duration(minutes: 2));
        open(async);
        expect(fakes.files.scans, hasLength(2));
        expect(fakes.catalog.scans, 2);
      }, watchable: const {});
    });

    test('a folder the OS stops telling of is read as the bar opens', () {
      run((async) {
        fakes.watching.fail(docs);
        pass(async, const Duration(minutes: 6));
        open(async);

        expect(fakes.files.scans, hasLength(2));
        // And watched again from then on.
        expect(fakes.watching.watched, contains(docs));
      });
    });

    test('everything is looked through every half hour regardless', () {
      run((async) {
        pass(async, const Duration(minutes: 29));
        expect(fakes.files.scans, hasLength(1));
        expect(fakes.catalog.scans, 1);

        pass(async, const Duration(minutes: 2));
        expect(fakes.files.scans, hasLength(2));
        expect(fakes.catalog.scans, 2);
      });
    });

    test('with files turned off only apps are looked for', () {
      run((async) {
        expect(fakes.watching.watched, [menu]);
        pass(async, const Duration(minutes: 31));

        expect(fakes.files.scans, isEmpty);
        expect(fakes.catalog.scans, 2);
      }, settings: const Settings(files: false));
    });

    test(
      'too much at once is one look, and not one after another',
      testOn: 'windows',
      () {
        void flood() {
          for (var i = 0; i < FolderWatch.most + 10; i++) {
            fakes.watching.created(docs, '$docs\\$i.txt');
          }
        }

        run((async) {
          // Soon after a look: left for when the bar is next opened.
          flood();
          pass(async, const Duration(seconds: 2));
          expect(fakes.files.scans, hasLength(1));
          expect(fakes.files.looks, isEmpty);
          open(async);
          expect(fakes.files.scans, hasLength(2));

          // Long after one: looked through there and then.
          pass(async, const Duration(minutes: 6));
          flood();
          pass(async, const Duration(seconds: 2));
          expect(fakes.files.scans, hasLength(3));
        });
      },
    );

    test('Reindex looks for apps and files again', () {
      run((async) {
        open(async);
        controller().setQuery('reindex');
        expect(titles().first, 'Reindex Apps and Files');
        fakes.catalog.names = ['Notepad', 'Paint'];

        unawaited(controller().openSelected());
        async.flushMicrotasks();

        expect(fakes.window.hides, 1);
        expect(fakes.catalog.scans, 2);
        expect(fakes.files.scans, hasLength(2));
        expect(state().appCount, 2);
      });
    });

    test('what was kept from last time is there at once', () {
      FakeAsync().run((async) {
        fakes = Fakes(apps: ['Notepad'])
          ..files.kept = ['$docs\\kept.txt', '$docs\\also.txt']
          ..files.files = ['$docs\\notes.txt'];
        container = ProviderContainer(overrides: fakes.overrides);
        final counts = <int>[];
        container.listen(
          barControllerProvider.select((s) => s.fileCount),
          (_, count) => counts.add(count),
        );
        unawaited(controller().start());
        async.flushMicrotasks();

        expect(counts, [2, 1]);
        container.dispose();
      });
    });
  });
}
