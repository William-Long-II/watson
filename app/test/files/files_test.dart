import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/files/file_catalog.dart';
import 'package:watson/files/files_source.dart';
import 'package:watson/files/folder_watch.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/search/result.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/settings.dart';

import '../support/fakes.dart';

void main() {
  const docs = 'C:\\Users\\sam\\Documents';

  group('walkFolders', () {
    late Directory root;

    setUp(() {
      root = Directory.systemTemp.createTempSync('watson-files');
      addTearDown(() => root.deleteSync(recursive: true));
    });

    void file(String path) =>
        File('${root.path}/$path'.replaceAll('\\', '/'))
            .createSync(recursive: true);

    List<String> names(List<FileEntry> found) =>
        [for (final entry in found) entry.name]..sort();

    test('finds files and folders, with where they are', () {
      file('budget.xlsx');
      file('Reports\\annual.pdf');

      final found = walkFolders([root.path]);

      expect(names(found), ['Reports', 'annual.pdf', 'budget.xlsx']);
      final annual = found.singleWhere((e) => e.name == 'annual.pdf');
      expect(
        annual.path,
        '${root.path}${Platform.pathSeparator}Reports${Platform.pathSeparator}annual.pdf',
      );
      expect(annual.isFolder, isFalse);
      expect(found.singleWhere((e) => e.name == 'Reports').isFolder, isTrue);
    });

    test('leaves out what nobody opens by name', () {
      file('keep.txt');
      file('.git\\config');
      file('node_modules\\left-pad\\index.js');
      file('desktop.ini');
      file('~\$letter.docx');
      file('Chrome.lnk');

      expect(names(walkFolders([root.path])), ['keep.txt']);
    });

    test('goes only so deep', () {
      file('a\\b\\c\\deep.txt');

      final found = walkFolders([root.path], maxDepth: 2);

      expect(names(found), ['a', 'b']);
    });

    test('stops at the limit, nearest the top first', () {
      file('sub\\one.txt');
      file('sub\\two.txt');
      file('top.txt');

      final found = walkFolders([root.path], limit: 2);

      expect(names(found), ['sub', 'top.txt']);
    });

    test('a folder listed twice, or inside another, is read once', () {
      file('sub\\one.txt');

      final found = walkFolders([
        root.path,
        '${root.path}${Platform.pathSeparator}',
        '${root.path}${Platform.pathSeparator}sub',
      ]);

      expect(names(found), ['one.txt', 'sub']);
    });

    test('a folder that is not there is passed over', () {
      file('one.txt');

      final found = walkFolders([
        '${root.path}${Platform.pathSeparator}missing',
        root.path,
      ]);

      expect(names(found), ['one.txt']);
    });
  });

  group('FilesSource', () {
    late FilesSource source;

    Future<void> fill(List<String> paths) async {
      source = FilesSource(
        FakeFileCatalog()..files = paths,
        home: 'C:\\Users\\sam',
      );
      await source.scan(const [docs]);
    }

    List<String> titles(String query) => [
      for (final result in source.search(query)) result.title,
    ];

    test('finds a file by letters typed together', testOn: 'windows', () async {
      await fill(['$docs\\Annual report.pdf', '$docs\\notes.txt']);

      final result = source.search('report').single;

      expect(result.title, 'Annual report.pdf');
      expect(result.subtitle, 'Documents');
      expect(result.kind, ResultKind.file);
      expect((result.action as OpenPath).path, '$docs\\Annual report.pdf');
      expect(result.highlights, [7, 8, 9, 10, 11, 12]);
      expect(result.id, 'file:c:\\users\\sam\\documents\\annual report.pdf');
    });

    test('says nothing for one letter, or for scattered ones', () async {
      await fill(['$docs\\notes.txt']);

      expect(source.search(''), isEmpty);
      expect(source.search('n'), isEmpty);
      expect(source.search('nts'), isEmpty);
      expect(titles('no'), ['notes.txt']);
    });

    test('sits under an app that matches in the same way', () async {
      await fill(['$docs\\notes.txt', '$docs\\my notes.txt']);

      final scores = {
        for (final result in source.search('notes')) result.title: result.score,
      };

      // An app's prefix is 10000, a word start 8000, a substring 6000.
      expect(scores['notes.txt'], inInclusiveRange(6000, 7000));
      expect(scores['my notes.txt'], inInclusiveRange(4000, 5000));
    });

    test('every word typed must be in the name', () async {
      await fill(['$docs\\Annual report 2025.pdf', '$docs\\Annual leave.docx']);

      expect(titles('annual 2025'), ['Annual report 2025.pdf']);
      expect(source.search('annual 2025').single.highlights, [
        0, 1, 2, 3, 4, 5, //
        14, 15, 16, 17,
      ]);
      expect(titles('annual zebra'), isEmpty);
    });

    test('a folder is found as a file is', testOn: 'windows', () async {
      await fill(['$docs\\Invoices\\']);

      final result = source.search('invo').single;

      expect(result.title, 'Invoices');
      expect((result.action as OpenPath).path, '$docs\\Invoices');
    });

    test('shows the best few of many', () async {
      await fill([for (var i = 100; i < 160; i++) '$docs\\scan $i.png']);

      expect(source.search('scan'), hasLength(FilesSource.shown));
      expect(titles('scan').first, 'scan 100.png');
    });

    test('f and a name lists files alone, loosely', () async {
      await fill(['$docs\\notes.txt', '$docs\\Annual report.pdf']);

      final results = source.search('f nts');

      expect(results.single.title, 'notes.txt');
      expect(results.single.exclusive, isTrue);
      expect(titles('f annual pdf'), ['Annual report.pdf']);
      expect(titles('fnotes'), isEmpty);
    });

    test('f says so when no file matches', () async {
      await fill(['$docs\\notes.txt']);

      final none = source.search('f zebra').single;

      expect(none.title, 'No file is called “zebra”');
      expect(none.action, isA<NoAction>());
      expect(none.exclusive, isTrue);
    });

    test(
      'a folder is walked into, and what is in it listed',
      testOn: 'windows',
      () async {
        await fill([
          '$docs\\Work\\',
          '$docs\\Work\\plan.txt',
          '$docs\\Work\\Old\\',
          '$docs\\Work\\Old\\plan 2019.txt',
          '$docs\\notes.txt',
        ]);

        final work = source.search('f work').single;
        expect(work.completion, 'f $docs\\Work\\');
        expect(source.search('f plan').first.completion, isNull);

        // Only what is in the folder itself, by name.
        expect(titles(work.completion!), ['Old', 'plan.txt']);
        expect(titles('F ${docs.toUpperCase()}\\WORK\\pl'), ['plan.txt']);
        // A separator taken off leaves the folder above, matched.
        expect(titles('f $docs\\Work'), ['Work']);
        expect(titles('f $docs\\Work\\Old\\'), ['plan 2019.txt']);
      },
    );

    test(
      'a folder with nothing known in it says so',
      testOn: 'windows',
      () async {
        await fill(['$docs\\notes.txt']);

        expect(titles('f C:\\Windows\\'), ['No file known in this folder']);
        expect(titles('f $docs\\zebra'), ['No file here is called “zebra”']);
        expect(source.search('f $docs\\zebra').single.exclusive, isTrue);
      },
    );

    test(
      'a file that comes is found inside its folder',
      testOn: 'windows',
      () async {
        final catalog = FakeFileCatalog()..files = ['$docs\\Work\\'];
        source = FilesSource(catalog, home: 'C:\\Users\\sam');
        await source.scan(const [docs]);
        expect(titles('f $docs\\Work\\'), ['No file known in this folder']);

        catalog.files = ['$docs\\Work\\', '$docs\\Work\\new.txt'];
        await source.change(
          [const FolderEvent('$docs\\Work\\new.txt', created: true)],
          const [docs],
        );

        expect(titles('f $docs\\Work\\'), ['new.txt']);
      },
    );

    test(
      'a folder walked before a new scan lists what that scan found',
      testOn: 'windows',
      () async {
        final catalog = FakeFileCatalog()..files = ['$docs\\old.txt'];
        source = FilesSource(catalog);
        await source.scan(const [docs]);
        expect(titles('f $docs\\'), ['old.txt']);

        catalog.files = ['$docs\\new.txt'];
        await source.scan(const [docs]);

        expect(titles('f $docs\\'), ['new.txt']);
      },
    );

    test(
      'on Linux, folders whose names differ in case are walked apart',
      testOn: 'linux',
      () async {
        source = FilesSource(
          _Entries([
            FileEntry(name: 'home', folder: '/', isFolder: true),
            FileEntry(name: 'a.txt', folder: '/home/u/Work'),
            FileEntry(name: 'b.txt', folder: '/home/u/work'),
          ]),
        );
        await source.scan(const ['/home']);

        expect(titles('f /'), ['home']);
        expect(source.search('f /').single.completion, 'f /home/');
        expect(titles('f /home/u/Work/'), ['a.txt']);
        expect(titles('f /home/u/work/'), ['b.txt']);
      },
    );

    test(
      'files of one kind share an icon; a program has its own',
      testOn: 'windows',
      () async {
        await fill([
          '$docs\\a.pdf',
          '$docs\\b.PDF',
          '$docs\\setup.exe',
          '$docs\\Work\\',
          '$docs\\Play\\',
          '$docs\\README',
        ]);

        String? icon(String query) => source.search(query).single.iconPath;

        expect(icon('a.pdf'), '$docs\\a.pdf');
        expect(icon('b.pdf'), '$docs\\a.pdf');
        expect(icon('setup'), isNull);
        expect(icon('play'), '$docs\\Work');
        expect(icon('readme'), '$docs\\README');
        expect(source.iconPaths, hasLength(3));
      },
    );

    test('a folder outside the user\'s own is given in full', () async {
      await fill(['D:\\Shared\\plan.txt', 'C:\\Users\\samuel\\plan b.txt']);

      expect(
        [for (final result in source.search('plan')) result.subtitle],
        ['D:\\Shared', 'C:\\Users\\samuel'],
      );
    });

    test('a scan overtaken by another changes nothing', () async {
      final catalog = FakeFileCatalog()..files = ['$docs\\old.txt'];
      source = FilesSource(catalog);
      final first = source.scan(const [docs]);
      catalog.files = ['$docs\\new.txt'];
      await Future.wait([
        first,
        source.scan(const ['D:\\']),
      ]);

      expect(titles('f txt'), ['new.txt']);
      expect(source.count, 1);
    });
  });

  group('in the bar', () {
    late Fakes fakes;
    late ProviderContainer container;
    var now = DateTime(2026, 3, 7, 9);

    BarState state() => container.read(barControllerProvider);
    BarController controller() =>
        container.read(barControllerProvider.notifier);

    Future<void> start({Settings settings = const Settings()}) async {
      now = DateTime(2026, 3, 7, 9);
      fakes = Fakes(apps: ['Notepad'], now: () => now)
        ..settings.write(settings.copyWith(webOffer: false))
        ..files.files = ['$docs\\notes.txt', '$docs\\Notebooks\\'];
      container = ProviderContainer(overrides: fakes.overrides);
      addTearDown(container.dispose);
      await controller().start();
    }

    test('looks in the usual folders until others are chosen', () async {
      await start();

      expect(fakes.files.scans, [
        [docs, 'C:\\Users\\sam\\Desktop'],
      ]);
      expect(state().fileCount, 2);
      expect(state().filesScanning, isFalse);
    });

    test('files come under apps, each kind under its heading', () async {
      await start();

      controller().setQuery('note');

      // "New Note", one of Watson's own commands, matches as well, and
      // the musical symbols last.
      expect(
        [for (final section in state().sections) section.title],
        ['Apps', 'Watson', 'Files', 'Emoji and symbols'],
      );
      expect(
        [for (final result in state().results) result.title],
        [
          'Notepad',
          'New Note',
          'Notebooks',
          'notes.txt',
          // Musical symbols, known by "note".
          'eighth note',
          'flat',
          'sharp',
        ],
      );
    });

    test(
      'Enter opens a file and Ctrl+Enter shows it in its folder',
      testOn: 'windows',
      () async {
        await start();
        controller().setQuery('notes');

        await controller().openSelected();
        expect(fakes.opener.opened, ['$docs\\notes.txt']);

        controller().setQuery('notes');
        await controller().openSelected(state().selectedResult!.more.first);
        expect(fakes.opener.revealed, ['$docs\\notes.txt']);
        expect(fakes.opener.opened, hasLength(1));
      },
    );

    test('moving a file to the bin does not count as using it', () async {
      await start();
      controller().setQuery('notes');
      final trash = state().selectedResult!.more.whereType<TrashPath>().single;

      await controller().openSelected(trash);
      expect(fakes.opener.trashed.single, endsWith('notes.txt'));
      expect(fakes.usage.isEmpty, isTrue);

      // Opening it does.
      controller().setQuery('notes');
      await controller().openSelected();
      expect(fakes.usage.isEmpty, isFalse);
    });

    test(
      'Tab walks into a folder and Shift+Tab back out',
      testOn: 'windows',
      () async {
        await start();
        controller().setQuery('notebo');

        controller().complete();
        expect(state().query, 'f $docs\\Notebooks\\');
        expect(state().results.single.title, 'No file known in this folder');

        controller().goUp();
        expect(state().query, 'f $docs\\');
        expect(state().results.first.title, 'Notebooks');
        controller().goUp();
        controller().goUp();
        controller().goUp();
        expect(state().query, 'f C:\\');
        // Nothing above the top.
        controller().goUp();
        expect(state().query, 'f C:\\');
      },
    );

    test('Tab on a row that shows a query fills it in', () async {
      await start();
      controller().setQuery('find fi');
      expect(state().selectedResult!.title, 'Find Files');

      controller().complete();
      expect(state().query, 'f ');

      // A file completes to nothing, and nothing changes.
      controller().setQuery('notes.txt');
      controller().complete();
      expect(state().query, 'notes.txt');
    });

    test('a file offers what the file manager would', () async {
      await start();
      controller().setQuery('notes.txt');
      expect(
        [for (final action in state().selectedResult!.more) action.label],
        [
          'Show in folder',
          if (!Platform.isLinux) 'Open with…',
          'Copy path',
          'Copy file',
          Platform.isMacOS ? 'Get Info' : 'Properties',
          Platform.isWindows ? 'Move to Recycle Bin' : 'Move to Trash',
        ],
      );

      controller().setQuery('notebooks');
      expect([
        for (final action in state().selectedResult!.more) action.label,
      ], contains('Copy folder'));
    });

    test('each of those reaches the file it is on', () async {
      await start();
      controller().setQuery('notes.txt');
      final file = state().selectedResult!;
      final path = (file.action as OpenPath).path;

      for (final action in file.more) {
        await controller().run(file, action);
      }

      expect(fakes.opener.revealed, [path]);
      expect(fakes.opener.openedWith, Platform.isLinux ? isEmpty : [path]);
      expect(fakes.clipboard.copied, [path]);
      expect(fakes.clipboard.copiedFiles, [
        [path],
      ]);
      expect(fakes.opener.inspected, [path]);
      expect(fakes.opener.trashed, [path]);
      expect(fakes.opener.opened, isEmpty);
    });

    test('turned off, no folder is read and no file is listed', () async {
      await start(settings: const Settings(files: false));

      controller().setQuery('notes');

      expect(fakes.files.scans, isEmpty);
      expect(state().results, isEmpty);
    });

    test('turning it off forgets the files, and on finds them', () async {
      await start();

      container.read(settingsProvider.notifier).setFiles(false);
      await pumpEventQueue();
      controller().setQuery('notes');
      expect(state().results, isEmpty);
      expect(state().fileCount, 0);

      container.read(settingsProvider.notifier).setFiles(true);
      await pumpEventQueue();
      controller().setQuery('notes');
      expect(state().results.single.title, 'notes.txt');
    });

    test('other folders are read as soon as they are chosen', () async {
      await start();

      container.read(settingsProvider.notifier).setFileFolders(['D:\\Work']);
      await pumpEventQueue();

      expect(fakes.files.scans.last, ['D:\\Work']);
      expect(fakes.settings.read().fileFolders, ['D:\\Work']);
    });

    test('opening the bar looks again once five minutes have gone', () async {
      await start();
      const shown = BarShown(nativeMs: 0, tookFocus: true);

      now = now.add(const Duration(minutes: 4));
      fakes.window.emit(shown);
      await pumpEventQueue();
      expect(fakes.files.scans, hasLength(1));

      now = now.add(const Duration(minutes: 2));
      fakes.window.emit(shown);
      await pumpEventQueue();
      expect(fakes.files.scans, hasLength(2));

      fakes.window.emit(shown);
      await pumpEventQueue();
      expect(fakes.files.scans, hasLength(2));
    });

    test(
      'the icons of files are read beside those of apps, which are '
      'not read again',
      testOn: 'windows',
      () async {
        await start();
        await pumpEventQueue();

        expect(fakes.icons.loads, 2);
        expect(fakes.icons.asked.first, ['C:\\apps\\Notepad.lnk']);
        expect(fakes.icons.asked.last, [
          '$docs\\notes.txt',
          '$docs\\Notebooks',
        ]);
      },
    );
  });

  test('the chosen folders survive being saved', () {
    const settings = Settings(files: false, fileFolders: ['D:\\Work']);
    final read = Settings.fromJson(settings.toJson());
    expect(read.files, isFalse);
    expect(read.fileFolders, ['D:\\Work']);

    final untouched = Settings.fromJson(const Settings().toJson());
    expect((untouched.files, untouched.fileFolders), (true, null));
  });
}

/// Whatever entries a test gives it, as they are.
class _Entries implements FileCatalog {
  _Entries(this.entries);
  final List<FileEntry> entries;

  @override
  Future<List<FileEntry>> scan(List<String> folders) async => entries;

  @override
  Future<List<FileEntry>> look(
    List<String> paths,
    List<String> folders,
  ) async => const [];

  @override
  Future<List<FileEntry>?> recall(List<String> folders) async => null;

  @override
  void forget() {}
}
