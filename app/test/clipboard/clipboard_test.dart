import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/clipboard/clipboard_history.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/search/result.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/providers.dart';
import 'package:watson/state/settings.dart';

import '../support/fakes.dart';

void main() {
  var clock = DateTime(2026, 12, 2, 12);
  DateTime now() => clock;

  setUp(() => clock = DateTime(2026, 12, 2, 12));

  group('ClipboardHistory', () {
    late Directory temp;
    late File file;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('watson_clipboard_test');
      file = File('${temp.path}/clipboard.json');
    });

    tearDown(() => temp.deleteSync(recursive: true));

    List<String?> texts(ClipboardHistory history) => [
      for (final entry in history.entries) entry.text,
    ];

    test('keeps the newest first', () {
      final history = ClipboardHistory(now: now)
        ..addText('one')
        ..addText('two');
      expect(texts(history), ['two', 'one']);
    });

    test('copying the same text again moves it to the front, once', () {
      final history = ClipboardHistory(now: now)
        ..addText('one')
        ..addText('two')
        ..addText('one');
      expect(texts(history), ['one', 'two']);
    });

    test('ignores blank text and whole documents', () {
      final history = ClipboardHistory(now: now)
        ..addText('  \n ')
        ..addText('x' * (ClipboardHistory.longest + 1));
      expect(history.entries, isEmpty);
    });

    test('drops the oldest beyond its limit', () {
      final history = ClipboardHistory(now: now);
      for (var i = 0; i < ClipboardHistory.limit + 5; i++) {
        history.addText('copy $i');
      }
      expect(history.entries, hasLength(ClipboardHistory.limit));
      expect(history.entries.first.text, 'copy ${ClipboardHistory.limit + 4}');
      expect(history.entries.last.text, 'copy 5');
    });

    test('is still there after a restart, with its times', () {
      ClipboardHistory(file: file, now: now)
        ..addText('first')
        ..addText('line one\nline two');

      final loaded = ClipboardHistory(file: file, now: now);
      expect(texts(loaded), ['line one\nline two', 'first']);
      expect(loaded.entries.first.copied, clock);
    });

    test('clear empties the file too', () {
      ClipboardHistory(file: file, now: now)
        ..addText('secret')
        ..clear();
      expect(file.readAsStringSync(), isNot(contains('secret')));
      expect(ClipboardHistory(file: file, now: now).entries, isEmpty);
    });

    test('a damaged file starts empty, and is set aside', () {
      file.writeAsStringSync('{ nope');
      final history = ClipboardHistory(file: file, now: now);
      expect(history.entries, isEmpty);

      history.addText('new');
      expect(File('${file.path}.unreadable').readAsStringSync(), '{ nope');
      expect(texts(ClipboardHistory(file: file, now: now)), ['new']);
    });
  });

  group('ClipboardSource', () {
    late ClipboardHistory history;
    late ClipboardSource source;

    setUp(() {
      history = ClipboardHistory(now: now);
      source = ClipboardSource(history);
    });

    test('says nothing unless the query starts with its keyword', () {
      history.addText('cbd oil');
      expect(source.search(''), isEmpty);
      expect(source.search('oil'), isEmpty);
      expect(source.search('cbd'), isEmpty);
    });

    test('the keyword alone lists everything, newest first', () {
      history
        ..addText('older')
        ..addText('newer');
      final results = source.search('cb');
      expect([for (final r in results) r.title], ['newer', 'older']);
      expect(results[0].score, greaterThan(results[1].score));
      expect(results[0].kind, ResultKind.clipboard);
    });

    test('words after the keyword filter, whatever their case', () {
      history
        ..addText('Meeting at Noon')
        ..addText('shopping list');
      final results = source.search('CB noon');
      expect(results.single.title, 'Meeting at Noon');
      expect(results.single.highlights, [11, 12, 13, 14]);
    });

    test('Enter pastes the whole text, not the shortened title', () {
      final text = 'first line\n  second line\n${'x' * 300}';
      history.addText(text);
      final result = source.search('cb').single;
      expect(result.title, startsWith('first line second line xxx'));
      expect(result.title, hasLength(120));
      expect((result.action as PasteText).text, text);
    });

    test('a long entry is cut for its row, never inside an emoji', () {
      history.addText('${'a' * 118}😀 and more');
      expect(source.search('cb').single.title, '${'a' * 118}…');
    });

    test('says how long ago and how many lines', () {
      history.addText('a\nb\nc');
      clock = clock.add(const Duration(minutes: 5));
      history.addText('single');
      clock = clock.add(const Duration(hours: 3));

      final results = source.search('cb');
      expect(results[0].subtitle, '3 h ago');
      expect(results[1].subtitle, '3 h ago · 3 lines');
    });

    test('says so when there is nothing to list', () {
      final empty = source.search('cb').single;
      expect(empty.title, 'Nothing copied yet');
      expect(empty.action, isA<NoAction>());
      expect(empty.exclusive, isTrue);

      history.addText('apples');
      expect(
        source.search('cb pears').single.title,
        'Nothing copied contains “pears”',
      );
    });

    test('ids do not carry the copied text', () {
      history.addText('hunter2');
      expect(source.search('cb').single.id, isNot(contains('hunter2')));
    });
  });

  group('in the bar', () {
    late Fakes fakes;
    late ProviderContainer container;

    BarState state() => container.read(barControllerProvider);
    BarController controller() =>
        container.read(barControllerProvider.notifier);

    Future<void> start({bool keep = true}) async {
      fakes = Fakes(apps: ['Calc'], now: now)
        ..settings.write(Settings(webOffer: false, clipboardHistory: keep));
      container = ProviderContainer(overrides: fakes.overrides);
      addTearDown(container.dispose);
      await controller().start();
    }

    test('what is copied elsewhere is remembered', () async {
      await start();
      fakes.window.emit(const ClipboardCopied('hello'));
      expect(fakes.history.entries.single.text, 'hello');
    });

    test('nothing is remembered with history off, and cb is silent', () async {
      await start(keep: false);
      fakes.window.emit(const ClipboardCopied('hello'));
      expect(fakes.history.entries, isEmpty);

      fakes.history.addText('from before');
      controller().setQuery('cb');
      expect(state().results, isEmpty);
    });

    test('Enter on an entry hides the bar, then copies and pastes', () async {
      await start();
      fakes.history.addText('paste me');
      controller().setQuery('cb');

      await controller().openSelected();

      expect(fakes.clipboard.copied, ['paste me']);
      expect(fakes.window.hides, 1);
      expect(fakes.window.pastes, 1);
      expect(fakes.usage.isEmpty, isTrue);
    });

    test('"Clipboard History" is found by name and shows the list', () async {
      await start();
      fakes.history.addText('an entry');
      controller().setQuery('clip');
      expect(state().results.first.title, 'Clipboard History');

      await controller().openSelected();

      expect(state().query, 'cb ');
      expect(state().results.single.title, 'an entry');
      expect(fakes.window.hides, 0);
    });

    test('Enter on "Nothing copied yet" does nothing at all', () async {
      await start();
      controller().setQuery('cb');
      expect(state().results.single.title, 'Nothing copied yet');

      await controller().openSelected();

      expect(fakes.window.hides, 0);
      expect(fakes.clipboard.copied, isEmpty);
      expect(fakes.window.pastes, 0);
    });

    List<String> labels() => [
      for (final action in state().selectedResult!.more) action.label,
    ];

    test('text can be copied without pasting, or deleted', () async {
      await start();
      fakes.history.addText('copy me');
      controller().setQuery('cb');
      expect(labels(), ['Copy', 'Mark', 'Pin', 'Delete from history']);

      await controller().openSelected(state().selectedResult!.more.first);

      expect(fakes.clipboard.copied, ['copy me']);
      expect(fakes.window.hides, 1);
      expect(fakes.window.pastes, 0);
    });

    test('deleting one keeps the bar up, on the entry after it', () async {
      await start();
      fakes.history
        ..addText('oldest')
        ..addText('middle')
        ..addText('newest');
      controller().setQuery('cb');
      controller().select(1);
      final middle = state().selectedResult!;

      await controller().openSelected(middle.more.last);

      expect(
        [for (final e in fakes.history.entries) e.text],
        ['newest', 'oldest'],
      );
      expect(fakes.window.hides, 0);
      expect(state().query, 'cb');
      expect(state().selectedResult!.title, 'oldest');
    });

    test('deleting the last leaves the bar saying so', () async {
      await start();
      fakes.history.addText('only');
      controller().setQuery('cb');

      await controller().openSelected(state().selectedResult!.more.last);

      expect(state().selectedResult!.title, 'Nothing copied yet');
    });

    test('the keyword shows clipboard entries and nothing else', () async {
      await start();
      fakes.history.addText('calc notes');
      controller().setQuery('cb c');
      expect([for (final r in state().results) r.kind], [ResultKind.clipboard]);
    });

    test('"Watson Settings" opens Settings and clears the query', () async {
      await start();
      controller().setQuery('settings');
      expect(state().results.first.title, 'Watson Settings');

      await controller().openSelected();

      expect(state().page, BarPage.settings);
      expect(state().query, '');
      expect(fakes.window.hides, 0);
    });

    test('"Quit Watson" quits', () async {
      await start();
      controller().setQuery('quit');

      await controller().openSelected();

      expect(fakes.window.quits, 1);
    });

    test('commands are not listed before the user types', () async {
      await start();
      expect([for (final r in state().results) r.kind], [ResultKind.app]);
    });
  });

  group('pictures and files', () {
    late Directory temp;
    late File file;
    late Directory images;

    Uint8List png(int seed) => Uint8List.fromList([137, 80, 78, 71, seed]);

    List<String> saved() => [
      if (images.existsSync())
        for (final found in images.listSync()) found.uri.pathSegments.last,
    ];

    ClipboardHistory open() =>
        ClipboardHistory(file: file, images: images, now: now);

    setUp(() {
      temp = Directory.systemTemp.createTempSync('watson_clipboard_test');
      file = File('${temp.path}/clipboard.json');
      images = Directory('${temp.path}/clipboard');
    });

    tearDown(() => temp.deleteSync(recursive: true));

    test('what is deleted is gone after a restart, with any picture file', () {
      final history = open()
        ..addText('kept')
        ..addText('secret')
        ..addImage(png(1), 10, 10);
      history
        ..remove(history.entries[0])
        ..remove(history.entries[0]);

      expect([for (final e in open().entries) e.text], ['kept']);
      expect(saved(), isEmpty);
    });

    test('files are one entry, and copying them again moves it up', () {
      final history = open()
        ..addFiles([r'C:\docs\a.txt', r'C:\docs\b.txt'])
        ..addText('between')
        ..addFiles([r'C:\docs\a.txt', r'C:\docs\b.txt']);
      expect(
        [for (final e in history.entries) e.kind],
        [ClipboardKind.files, ClipboardKind.text],
      );
      expect(open().entries.first.paths, [r'C:\docs\a.txt', r'C:\docs\b.txt']);
    });

    test('a picture is saved once however often it is copied', () {
      final history = open()
        ..addImage(png(1), 640, 480)
        ..addImage(png(1), 640, 480);
      expect(history.entries, hasLength(1));
      expect(saved(), hasLength(1));
      expect(
        File(history.imagePath(history.entries.single)).existsSync(),
        isTrue,
      );

      final loaded = open().entries.single;
      expect(loaded.kind, ClipboardKind.image);
      expect((loaded.width, loaded.height), (640, 480));
    });

    test('only the newest pictures are kept, and their files with them', () {
      final history = open();
      for (var i = 0; i < ClipboardHistory.imageLimit + 3; i++) {
        history.addImage(png(i), 10, 10);
      }
      expect(history.entries, hasLength(ClipboardHistory.imageLimit));
      expect(saved(), hasLength(ClipboardHistory.imageLimit));
    });

    test('clear deletes the pictures too', () {
      open()
        ..addImage(png(1), 10, 10)
        ..clear();
      expect(saved(), isEmpty);
    });

    test('a picture whose file has gone is forgotten', () {
      final history = open()
        ..addText('kept')
        ..addImage(png(1), 10, 10);
      File(history.imagePath(history.entries.first)).deleteSync();
      expect([for (final e in open().entries) e.kind], [ClipboardKind.text]);
    });

    test('a name that points out of the folder is not trusted', () {
      file.writeAsStringSync(
        '{"entries":[{"kind":"image","copied":1,"image":"../../x.png",'
        '"width":1,"height":1}]}',
      );
      expect(open().entries, isEmpty);
    });

    test('a damaged file is set aside with its pins and their pictures', () {
      final history = open()
        ..addText('pinned text')
        ..addImage(png(1), 10, 10);
      for (final entry in history.entries.toList()) {
        history.togglePin(entry);
      }
      final picture = File(
        history.imagePath(
          history.entries.singleWhere((e) => e.kind == ClipboardKind.image),
        ),
      );
      final whole = file.readAsStringSync();
      final damaged = whole.substring(0, whole.length - 3);
      file.writeAsStringSync(damaged);
      final aside = File('${file.path}.unreadable');
      // As it would be if written a while ago, as the picture was.
      final before = DateTime.now().subtract(const Duration(hours: 1));
      file.setLastModifiedSync(before);
      picture.setLastModifiedSync(before.subtract(const Duration(minutes: 1)));

      final reopened = open();
      expect(reopened.entries, isEmpty);
      expect(aside.readAsStringSync(), damaged);

      // Copying more, and past the picture limit, saves a new list and
      // cleans up its own pictures, but not those the old one names.
      for (var i = 0; i < ClipboardHistory.imageLimit + 2; i++) {
        reopened.addImage(png(10 + i), 4, 4);
      }
      reopened.clear(keepPinned: true);
      expect(saved(), [picture.uri.pathSegments.last]);
      expect(open().entries, isEmpty);
      expect(picture.existsSync(), isTrue);
      expect(aside.readAsStringSync(), damaged);

      // Pinned entries go only when the history is forgotten outright.
      open().clear();
      expect(aside.existsSync(), isFalse);
      expect(saved(), isEmpty);
    });

    test(
      'turned off, it forgets a list that was held when it opened',
      // Only Windows stops another program reading a locked file.
      skip: !Platform.isWindows,
      () {
        final history = open()
          ..addText('pinned text')
          ..addImage(png(1), 10, 10);
        for (final entry in history.entries.toList()) {
          history.togglePin(entry);
        }
        final held = file.openSync()..lockSync();
        final reopened = open();
        held
          ..unlockSync()
          ..closeSync();

        reopened.clear();

        expect(File('${file.path}.unreadable').existsSync(), isFalse);
        expect(saved(), isEmpty);
        expect(open().entries, isEmpty);
      },
    );

    test('forgetting everything forgets a list set aside too', () {
      file.writeAsStringSync('{ nope');
      final history = open();
      expect(history.setAside, '${file.path}.unreadable');

      history.clear();

      expect(File('${file.path}.unreadable').existsSync(), isFalse);
      expect(history.setAside, isNull);
    });

    test('with nowhere to put pictures, none are kept', () {
      final history = ClipboardHistory(now: now)..addImage(png(1), 10, 10);
      expect(history.entries, isEmpty);
    });

    test('a file written before there were kinds still loads', () {
      final copied = clock.millisecondsSinceEpoch;
      file.writeAsStringSync('{"entries":[{"text":"old","copied":$copied}]}');
      expect(open().entries.single.text, 'old');
    });

    test('what was copied over a month ago is not kept', () {
      open()
        ..addText('old')
        ..addImage(png(1), 4, 4);
      clock = clock.add(const Duration(days: 29));
      open().addText('newer');
      expect(open().entries, hasLength(3));

      // Gone when the history is next opened, and its picture with it.
      clock = clock.add(const Duration(days: 2));
      final history = open();
      expect([for (final e in history.entries) e.text], ['newer']);
      expect(file.readAsStringSync(), isNot(contains('old')));
      expect(images.listSync(), isEmpty);

      // And when something is copied, in a Watson that stays open.
      clock = clock.add(const Duration(days: 30));
      history.addText('newest');
      expect([for (final e in history.entries) e.text], ['newest']);
    });

    test('rows say what each entry is', () {
      final history = open()
        ..addFiles([r'C:\docs\a.txt', r'C:\docs\b.txt'])
        ..addFiles([r'C:\docs\report.pdf'])
        ..addImage(png(1), 640, 480);
      final results = ClipboardSource(history).search('cb');

      expect(results[0].title, 'Image');
      expect(results[0].subtitle, 'just now · 640 × 480');
      expect(results[0].picturePath, history.imagePath(history.entries[0]));
      expect((results[0].action as PasteImage).path, results[0].picturePath);

      expect(results[1].title, 'report.pdf');
      expect(results[1].subtitle, r'just now · C:\docs');
      expect(results[2].title, 'a.txt and 1 more');
      expect((results[2].action as PasteFiles).paths, hasLength(2));
    });

    test('files are found by any part of their path, pictures as images', () {
      final history = open()
        ..addFiles([r'C:\Invoices\march.pdf'])
        ..addImage(png(1), 10, 10)
        ..addText('unrelated');
      final source = ClipboardSource(history);
      expect(source.search('cb invoices').single.title, 'march.pdf');
      expect(source.search('cb image').single.title, 'Image');
    });

    test('a kind that is switched off is not listed', () {
      final history = open()
        ..addFiles([r'C:\a.txt'])
        ..addImage(png(1), 10, 10)
        ..addText('words');
      final titles = [
        for (final r in ClipboardSource(
          history,
          images: false,
          files: false,
        ).search('cb'))
          r.title,
      ];
      expect(titles, ['words']);
    });

    group('in the bar', () {
      late Fakes fakes;
      late ProviderContainer container;

      BarController controller() =>
          container.read(barControllerProvider.notifier);
      SearchResult chosen() =>
          container.read(barControllerProvider).selectedResult!;

      Future<void> start([Settings settings = const Settings()]) async {
        fakes = Fakes(now: now, clipboardImages: images)
          ..settings.write(settings.copyWith(webOffer: false));
        container = ProviderContainer(overrides: fakes.overrides);
        addTearDown(container.dispose);
        await controller().start();
      }

      void copyBoth() {
        fakes.window
          ..emit(ClipboardImageCopied(png(1), 10, 10))
          ..emit(const ClipboardFilesCopied([r'C:\a.txt']));
      }

      test('copied pictures and files are remembered', () async {
        await start();
        copyBoth();
        expect(
          [for (final e in fakes.history.entries) e.kind],
          [ClipboardKind.files, ClipboardKind.image],
        );
      });

      test('each can be switched off on its own', () async {
        await start(const Settings(clipboardImages: false));
        copyBoth();
        expect(fakes.history.entries.single.kind, ClipboardKind.files);

        container.read(settingsProvider.notifier)
          ..setClipboardImages(true)
          ..setClipboardFiles(false);
        fakes.history.clear();
        copyBoth();
        expect(fakes.history.entries.single.kind, ClipboardKind.image);
      });

      test('the window is told which kinds to report', () async {
        await start();
        expect(fakes.window.clipboardKinds, (true, true, true));

        container.read(settingsProvider.notifier).setClipboardImages(false);
        expect(fakes.window.clipboardKinds, (true, false, true));

        container.read(settingsProvider.notifier).setClipboardHistory(false);
        expect(fakes.window.clipboardKinds, (false, false, false));
      });

      test('Enter on files copies the files themselves and pastes', () async {
        await start();
        fakes.history.addFiles([r'C:\a.txt']);
        controller().setQuery('cb');

        await controller().openSelected();

        expect(fakes.clipboard.copiedFiles, [
          [r'C:\a.txt'],
        ]);
        expect(fakes.clipboard.copied, isEmpty);
        expect(fakes.window.pastes, 1);
      });

      test('files can be pasted as their paths, or copied', () async {
        await start();
        fakes.history.addFiles(['/docs/a.txt', '/docs/b.txt']);
        controller().setQuery('cb');
        expect(
          [for (final action in chosen().more) action.label],
          ['Paste as plain text', 'Copy', 'Mark', 'Pin', 'Delete from history'],
        );

        await controller().openSelected(chosen().more[0]);
        expect(fakes.clipboard.copied, ['/docs/a.txt\n/docs/b.txt']);
        expect(fakes.window.pastes, 1);

        controller().setQuery('cb');
        await controller().openSelected(chosen().more[1]);
        expect(fakes.clipboard.copiedFiles, [
          ['/docs/a.txt', '/docs/b.txt'],
        ]);
        expect(fakes.window.pastes, 1);
      });

      test('a picture can be copied, or deleted with its file', () async {
        await start();
        fakes.history.addImage(png(1), 10, 10);
        final file = File(
          fakes.history.imagePath(fakes.history.entries.single),
        );
        expect(file.existsSync(), isTrue);
        controller().setQuery('cb');

        await controller().openSelected(chosen().more.first);
        expect(fakes.clipboard.copiedImages, [file.path]);
        expect(fakes.window.pastes, 0);

        controller().setQuery('cb');
        await controller().openSelected(chosen().more.last);
        expect(fakes.history.entries, isEmpty);
        expect(file.existsSync(), isFalse);
      });

      test('Enter on a picture copies the picture and pastes', () async {
        await start();
        fakes.history.addImage(png(1), 10, 10);
        controller().setQuery('cb');

        await controller().openSelected();

        expect(fakes.clipboard.copiedImages, [
          fakes.history.imagePath(fakes.history.entries.single),
        ]);
        expect(fakes.window.pastes, 1);
      });
    });
  });

  group('pinned', () {
    late Directory temp;
    late File file;
    late Directory images;

    ClipboardHistory open() =>
        ClipboardHistory(file: file, images: images, now: now);
    List<String?> texts(ClipboardHistory history) => [
      for (final entry in history.entries) entry.text,
    ];
    ClipboardEntry named(ClipboardHistory history, String text) =>
        history.entries.firstWhere((entry) => entry.text == text);

    setUp(() {
      temp = Directory.systemTemp.createTempSync('watson_clipboard_test');
      file = File('${temp.path}/clipboard.json');
      images = Directory('${temp.path}/clipboard');
    });

    tearDown(() => temp.deleteSync(recursive: true));

    test('a pinned entry goes to the top and stays above newer copies', () {
      final history = open()
        ..addText('one')
        ..addText('two')
        ..addText('three');
      final pinned = history.togglePin(named(history, 'one'))!;
      expect(pinned.pinned, isTrue);
      history.addText('four');
      expect(texts(history), ['one', 'four', 'three', 'two']);

      // The last pinned is the first.
      history.togglePin(named(history, 'three'));
      expect(texts(history), ['three', 'one', 'four', 'two']);
    });

    test('unpinned, it goes back among the rest by when it was copied', () {
      final history = open()..addText('old');
      clock = clock.add(const Duration(minutes: 1));
      history.addText('middle');
      clock = clock.add(const Duration(minutes: 1));
      history
        ..addText('new')
        ..togglePin(named(history, 'middle'));
      expect(texts(history), ['middle', 'new', 'old']);

      final unpinned = history.togglePin(named(history, 'middle'))!;
      expect(unpinned.pinned, isFalse);
      expect(texts(history), ['new', 'middle', 'old']);

      history
        ..togglePin(named(history, 'new'))
        ..togglePin(named(history, 'old'))
        ..togglePin(named(history, 'old'));
      expect(texts(history), ['new', 'middle', 'old']);
    });

    test('files and pictures keep all they hold, pinned and reopened', () {
      final history = open()
        ..addFiles([r'C:\docs\a.txt', r'C:\docs\b.txt'])
        ..addImage(Uint8List.fromList([137, 80, 78, 71, 1]), 640, 480);
      history
        ..togglePin(history.entries.last)
        ..togglePin(history.entries.last);
      for (final reopened in [history, open()]) {
        final [picture, files] = reopened.entries;
        expect(files.pinned && picture.pinned, isTrue);
        expect(files.paths, [r'C:\docs\a.txt', r'C:\docs\b.txt']);
        expect((picture.width, picture.height), (640, 480));
        for (final row in ClipboardSource(reopened).search('cb')) {
          expect(row.more.whereType<PinCopy>().single.label, 'Unpin');
        }
      }
    });

    test('unpinned, it goes below what is still pinned', () {
      final history = open()..addText('older');
      clock = clock.add(const Duration(minutes: 1));
      history
        ..addText('newer')
        ..togglePin(named(history, 'older'))
        ..togglePin(named(history, 'newer'))
        ..togglePin(named(history, 'newer'));
      expect(texts(history), ['older', 'newer']);
      expect(named(history, 'older').pinned, isTrue);
    });

    test('an entry no longer in the history is left alone', () {
      final history = open()..addText('one');
      final entry = history.entries.single;
      history.togglePin(entry);
      expect(history.togglePin(entry), isNull);
      expect(history.entries.single.pinned, isTrue);
    });

    test('unpinned, it counts against the limits again', () {
      final history = open()..addText('first');
      history.togglePin(history.entries.single);
      for (var i = 0; i < ClipboardHistory.limit; i++) {
        history.addText('copy $i');
      }
      history.togglePin(history.entries.first);
      expect(history.entries, hasLength(ClipboardHistory.limit));
      expect(texts(open()).last, 'copy 0');
    });

    test('unpinned after a month, it goes', () {
      final history = open()..addText('old');
      history.togglePin(history.entries.single);
      clock = clock.add(const Duration(days: 31));
      history.togglePin(history.entries.single);
      expect(history.entries, isEmpty);
      expect(open().entries, isEmpty);
    });

    group('Unpin asks first when it would delete the entry', () {
      PinCopy unpin(ClipboardHistory history) =>
          ClipboardSource(history)
              .search('cb')
              .first
              .more
              .whereType<PinCopy>()
              .single;

      test('copied more than a month ago', () {
        final history = open()..addText('old');
        history.togglePin(history.entries.single);
        clock = clock.add(const Duration(days: 29));
        expect(history.unpinDrops(history.entries.single), isFalse);
        expect(unpin(history).confirm, isNull);

        clock = clock.add(const Duration(days: 2));
        expect(history.unpinDrops(history.entries.single), isTrue);
        expect(unpin(history).confirm, 'Enter again to unpin and delete it');
      });

      test('with the hundred kept all newer', () {
        final history = open()..addText('first');
        history.togglePin(history.entries.single);
        for (var i = 0; i < ClipboardHistory.limit - 1; i++) {
          history.addText('copy $i');
        }
        expect(unpin(history).confirm, isNull);

        history.addText('one more');
        expect(unpin(history).confirm, isNotNull);
      });

      test('with the twenty pictures kept all newer', () {
        final history = open()
          ..addImage(Uint8List.fromList([137, 80, 78, 71, 255]), 10, 10);
        history.togglePin(history.entries.single);
        for (var i = 0; i < ClipboardHistory.imageLimit - 1; i++) {
          history.addImage(Uint8List.fromList([137, 80, 78, 71, i]), 10, 10);
        }
        expect(unpin(history).confirm, isNull);

        history.addImage(Uint8List.fromList([137, 80, 78, 71, 254]), 10, 10);
        expect(unpin(history).confirm, isNotNull);
      });

      test('Pin never asks, nor does an entry no longer here', () {
        final history = open()..addText('old');
        clock = clock.add(const Duration(days: 29));
        expect(unpin(history).confirm, isNull);
        final entry = history.entries.single;
        history.togglePin(entry);
        clock = clock.add(const Duration(days: 2));
        expect(history.unpinDrops(entry), isFalse);
      });
    });

    test('emptying can keep what is pinned, or not', () {
      final history = open()
        ..addText('pinned')
        ..addText('passing');
      history
        ..togglePin(named(history, 'pinned'))
        ..clear(keepPinned: true);
      expect(texts(open()), ['pinned']);
      history.clear();
      expect(open().entries, isEmpty);
    });

    test('is still pinned, and first, after a restart', () {
      final history = open()
        ..addText('pinned')
        ..addText('newer');
      history.togglePin(named(history, 'pinned'));
      final loaded = open();
      expect(texts(loaded), ['pinned', 'newer']);
      expect(loaded.entries.first.pinned, isTrue);
      expect(loaded.entries.last.pinned, isFalse);
    });

    test('a file listing a pinned entry after the rest puts it first', () {
      final at = clock.millisecondsSinceEpoch;
      file.writeAsStringSync(
        '{"entries":[{"text":"rest","copied":$at},'
        '{"text":"pin","copied":$at,"pinned":true}]}',
      );
      expect(texts(open()), ['pin', 'rest']);
    });

    test('never drops out of the hundred kept', () {
      final history = open()..addText('keep me');
      history.togglePin(history.entries.single);
      for (var i = 0; i < ClipboardHistory.limit + 5; i++) {
        history.addText('copy $i');
      }
      expect(history.entries, hasLength(ClipboardHistory.limit + 1));
      expect(history.entries.first.text, 'keep me');
      expect(history.entries.last.text, 'copy 5');
    });

    test('is kept past a month', () {
      final history = open()
        ..addText('keep me')
        ..addText('let go');
      history.togglePin(named(history, 'keep me'));
      clock = clock.add(const Duration(days: 31));
      expect(texts(open()), ['keep me']);
      open().addText('new');
      expect(texts(open()), ['keep me', 'new']);
    });

    test('pinned pictures leave room for the newest', () {
      final history = open()
        ..addImage(Uint8List.fromList([137, 80, 78, 71, 255]), 10, 10);
      history.togglePin(history.entries.single);
      for (var i = 0; i < ClipboardHistory.imageLimit + 3; i++) {
        history.addImage(Uint8List.fromList([137, 80, 78, 71, i]), 10, 10);
      }
      expect(history.entries, hasLength(ClipboardHistory.imageLimit + 1));
      expect(history.entries.first.pinned, isTrue);
      expect(images.listSync(), hasLength(ClipboardHistory.imageLimit + 1));

      // Unpinned, the oldest picture goes, and its file with it.
      history.togglePin(history.entries.first);
      expect(history.entries, hasLength(ClipboardHistory.imageLimit));
      expect(images.listSync(), hasLength(ClipboardHistory.imageLimit));
    });

    test('copied again, it stays pinned where it is', () {
      final history = open()
        ..addText('a')
        ..addText('b')
        ..addText('c');
      history
        ..togglePin(named(history, 'a'))
        ..togglePin(named(history, 'b'));
      clock = clock.add(const Duration(hours: 2));
      history.addText('a');
      expect(texts(history), ['b', 'a', 'c']);
      expect(named(history, 'a').pinned, isTrue);
      expect(named(history, 'a').copied, clock);
    });

    test('rows say it is pinned, and offer to unpin', () {
      final history = open()..addText('pinned');
      clock = clock.add(const Duration(hours: 3));
      history.togglePin(history.entries.single);
      final row = ClipboardSource(history).search('cb').single;
      expect(row.subtitle, 'Pinned · 3 h ago');
      expect(
        [for (final a in row.more) a.label],
        ['Copy', 'Mark', 'Unpin', 'Delete from history'],
      );
    });

    group('in the bar', () {
      late Fakes fakes;
      late ProviderContainer container;

      BarState state() => container.read(barControllerProvider);
      BarController controller() =>
          container.read(barControllerProvider.notifier);
      ResultAction pin() => state().selectedResult!.more.firstWhere(
        (action) => action is PinCopy,
      );

      setUp(() async {
        fakes = Fakes(apps: ['Calc'], now: now)
          ..settings.write(Settings(webOffer: false));
        container = ProviderContainer(overrides: fakes.overrides);
        addTearDown(container.dispose);
        await controller().start();
        fakes.history
          ..addText('oldest')
          ..addText('middle')
          ..addText('newest');
      });

      test('pinning keeps the bar up, highlighting the entry', () async {
        controller()
          ..setQuery('cb')
          ..select(2);

        await controller().openSelected(pin());

        expect(fakes.window.hides, 0);
        expect(state().query, 'cb');
        expect(
          [for (final r in state().results) r.title],
          ['oldest', 'newest', 'middle'],
        );
        expect(state().selected, 0);
        expect(state().selectedResult!.subtitle, startsWith('Pinned'));
        expect(fakes.usage.isEmpty, isTrue);
      });

      test('unpinning follows the entry back down', () async {
        fakes.history.togglePin(fakes.history.entries.last);
        controller().setQuery('cb');
        expect(pin().label, 'Unpin');

        await controller().openSelected(pin());

        expect(state().selectedResult!.title, 'oldest');
        expect(state().selected, 2);
        expect(fakes.history.entries.every((e) => !e.pinned), isTrue);
      });

      test(
        'unpinning that deletes leaves the highlight in its place',
        () async {
          fakes.history.togglePin(fakes.history.entries.last);
          clock = clock.add(const Duration(days: 31));
          fakes.history.addText('today');
          controller().setQuery('cb');
          expect(pin().confirm, isNotNull);

          await controller().openSelected(pin());

          expect(fakes.history.entries.map((e) => e.text), ['today']);
          expect(state().selected, 0);
          expect(state().selectedResult!.title, 'today');
        },
      );

      test('turning the history off forgets the pinned too', () async {
        fakes.history.togglePin(fakes.history.entries.first);
        container.read(settingsProvider.notifier).setClipboardHistory(false);
        expect(fakes.history.entries, isEmpty);
      });

      test('a filtered list stays filtered', () async {
        controller().setQuery('cb mid');
        await controller().openSelected(pin());
        expect(state().query, 'cb mid');
        expect(state().selectedResult!.title, 'middle');
      });

      test('Up does not bring back a query that only pinned', () async {
        controller().setQuery('cb mid');
        await controller().openSelected(pin());
        controller().setQuery('');
        expect(controller().recallEarlier(), isFalse);
      });
    });
  });

  group('marked', () {
    late ClipboardHistory history;
    late ClipboardMarks marks;
    late ClipboardSource source;

    ClipboardEntry named(String text) =>
        history.entries.firstWhere((entry) => entry.text == text);
    List<String?> subtitles() => [
      for (final row in source.search('cb')) row.subtitle,
    ];
    String pasted() => (source.search('cb').last.action as PasteText).text;

    setUp(() {
      history = ClipboardHistory(now: now)
        ..addText('one')
        ..addFiles([r'C:\docs\a.txt', r'C:\docs\b.txt'])
        ..addText('two');
      marks = ClipboardMarks();
      source = ClipboardSource(history, marks: marks);
    });

    test('nothing marked, each row pastes itself', () {
      final rows = source.search('cb');
      expect((rows.first.action as PasteText).text, 'two');
      expect(rows[1].action, isA<PasteFiles>());
    });

    test('with any marked, every row pastes them, one to a line', () {
      marks
        ..toggle(named('two'))
        ..toggle(history.entries[1])
        ..toggle(named('one'));
      for (final row in source.search('cb')) {
        expect(row.action.label, 'Paste 3 marked');
        expect(
          (row.action as PasteText).text,
          'two\nC:\\docs\\a.txt\nC:\\docs\\b.txt\none',
        );
      }
      expect(subtitles(), [
        'Marked 1 · just now',
        'Marked 2 · just now · C:\\docs',
        'Marked 3 · just now',
      ]);
    });

    test('in the order they were marked, not the order listed', () {
      marks
        ..toggle(named('one'))
        ..toggle(named('two'));
      expect(pasted(), 'one\ntwo');
      expect(subtitles().first, 'Marked 2 · just now');
    });

    test('marking again unmarks, and the rest close up', () {
      marks
        ..toggle(named('one'))
        ..toggle(named('two'))
        ..toggle(named('one'));
      expect(pasted(), 'two');
      expect(subtitles(), [
        'Marked 1 · just now',
        'just now · C:\\docs',
        'just now',
      ]);
      marks.toggle(named('two'));
      expect(marks.isEmpty, isTrue);
      expect(source.search('cb').first.action, isA<PasteText>());
      expect(source.search('cb').first.action.label, 'Paste');
    });

    test('the action says whether the row is marked', () {
      marks.toggle(named('two'));
      final rows = source.search('cb');
      String label(SearchResult row) =>
          row.more.whereType<MarkCopy>().single.label;
      expect(label(rows.first), 'Unmark');
      expect(label(rows[1]), 'Mark');
      marks.toggle(history.entries[1]);
      expect(label(source.search('cb')[1]), 'Unmark');
    });

    test('marked, a row still pastes on its own as Ctrl+Enter', () {
      marks.toggle(named('one'));
      final [text, files, _] = source.search('cb');
      expect((text.more.first as PasteText).text, 'two');
      expect(files.more.first, isA<PasteFiles>());
    });

    test('marks on entries gone, or not listed, count for nothing', () {
      marks
        ..toggle(history.entries[1])
        ..toggle(named('one'));
      final noFiles = ClipboardSource(history, marks: marks, files: false);
      final rows = noFiles.search('cb');
      expect(rows.first.action.label, 'Paste 1 marked');
      expect(rows.last.subtitle, 'Marked 1 · just now');

      history.clear();
      history.addText('fresh');
      final fresh = source.search('cb').single;
      expect(fresh.action.label, 'Paste');
      expect(fresh.subtitle, 'just now');
    });

    test('only the same copy shares a mark', () {
      history
        ..addFiles([r'C:\docs\a.txt'])
        ..addText(r'C:\docs\a.txt');
      // Files that start alike, and text that reads like a file.
      expect(history.entries, hasLength(5));
      marks.toggle(history.entries.first);
      expect(pasted(), r'C:\docs\a.txt');
      expect(subtitles().where((s) => s!.startsWith('Marked')), hasLength(1));
    });

    test('pictures cannot be marked', () {
      final temp = Directory.systemTemp.createTempSync('watson_marks');
      addTearDown(() => temp.deleteSync(recursive: true));
      final withPicture = ClipboardHistory(images: temp, now: now)
        ..addImage(Uint8List.fromList([137, 80, 78, 71]), 2, 2);
      final row = ClipboardSource(
        withPicture,
        marks: marks,
      ).search('cb').single;
      expect(row.more.whereType<MarkCopy>(), isEmpty);
    });

    test('a marked entry no longer in the history is left out', () {
      marks
        ..toggle(named('one'))
        ..toggle(named('two'));
      history.remove(named('one'));
      expect(pasted(), 'two');
    });

    test('pinning a marked entry keeps it marked', () {
      marks.toggle(named('one'));
      history.togglePin(named('one'));
      expect(subtitles().first, 'Marked 1 · Pinned · just now');
    });

    group('in the bar', () {
      late Fakes fakes;
      late ProviderContainer container;

      BarState state() => container.read(barControllerProvider);
      BarController controller() =>
          container.read(barControllerProvider.notifier);
      ResultAction mark() =>
          state().selectedResult!.more.whereType<MarkCopy>().single;

      setUp(() async {
        fakes = Fakes(apps: ['Calc'], now: now)
          ..settings.write(Settings(webOffer: false));
        container = ProviderContainer(overrides: fakes.overrides);
        addTearDown(container.dispose);
        await controller().start();
        fakes.history
          ..addText('oldest')
          ..addText('middle')
          ..addText('newest');
      });

      test('marking keeps the bar up, on the same row', () async {
        controller()
          ..setQuery('cb')
          ..select(1);

        await controller().openSelected(mark());

        expect(fakes.window.hides, 0);
        expect(state().query, 'cb');
        expect(state().selected, 1);
        expect(state().selectedResult!.subtitle, startsWith('Marked 1'));
        controller().setQuery('');
        expect(controller().recallEarlier(), isFalse);
      });

      test('Enter then pastes the marked together, and the marks go', () async {
        controller().setQuery('cb');
        await controller().openSelected(mark());
        controller().select(2);
        await controller().openSelected(mark());

        await controller().openSelected();

        expect(fakes.clipboard.copied, ['newest\noldest']);
        expect(fakes.window.pastes, 1);
        expect(container.read(clipboardMarksProvider).isEmpty, isTrue);
      });

      test('closing the bar forgets the marks', () async {
        controller().setQuery('cb');
        await controller().openSelected(mark());
        await controller().dismiss();
        controller().setQuery('cb');
        expect(state().selectedResult!.action.label, 'Paste');
      });

      test('deleting a marked entry unmarks it', () async {
        controller().setQuery('cb');
        await controller().openSelected(mark());
        final forget = state().selectedResult!.more.whereType<ForgetCopy>();
        await controller().openSelected(forget.single);
        expect(container.read(clipboardMarksProvider).isEmpty, isTrue);
        expect(state().selectedResult!.action.label, 'Paste');
      });
    });
  });
}
