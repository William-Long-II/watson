import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watson/notes/note_store.dart';
import 'package:watson/notes/notes_source.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/search/engine.dart';
import 'package:watson/search/result.dart';
import 'package:watson/search/usage.dart';
import 'package:watson/state/action_runner.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/providers.dart';
import 'package:watson/state/settings.dart';
import 'package:watson/ui/app.dart';

import '../support/fakes.dart';

void main() {
  group('Note', () {
    Note note(String text) =>
        Note(file: 'a.md', text: text, modified: DateTime(2026));

    test('is called by its first line, without a heading mark', () {
      expect(note('Shopping\nmilk').title, 'Shopping');
      expect(note('\n\n## Plans for May\nx').title, 'Plans for May');
      expect(note('  \n').title, 'Untitled');
    });

    test('previews what follows the title, on one line', () {
      expect(note('Shopping\n\nmilk\n  eggs').preview, 'milk eggs');
      expect(note('Shopping').preview, '');
      expect(note('T\n${'word ' * 40}').preview, hasLength(80));
    });
  });

  group('NoteStore on disk', () {
    late Directory folder;
    late NoteStore store;
    var now = DateTime(2026, 3, 7, 9);

    setUp(() async {
      folder = Directory.systemTemp.createTempSync('watson-notes');
      addTearDown(() => folder.deleteSync(recursive: true));
      now = DateTime(2026, 3, 7, 9);
      store = NoteStore(now: () => now);
      await store.open(Directory('${folder.path}/notes'));
    });

    String onDisk(String file) =>
        File('${folder.path}/notes/$file').readAsStringSync();

    List<String> files() => [
      for (final entity in Directory('${folder.path}/notes').listSync())
        entity.path.substring(
          entity.path.lastIndexOf(Platform.pathSeparator) + 1,
        ),
    ]..sort();

    test('a new note becomes a file named after its title', () {
      final note = store.save(null, 'Shopping\nmilk')!;

      expect(note.file, 'Shopping.md');
      expect(onDisk('Shopping.md'), 'Shopping\nmilk');
      expect(store.notes.single.title, 'Shopping');
    });

    test('a note on disk can be shown in its folder', () {
      final note = store.save(null, 'Shopping\nmilk')!;
      final row = NotesSource(store).search('n ').last;

      expect(
        store.pathOf(note),
        endsWith('${Platform.pathSeparator}Shopping.md'),
      );
      expect(File(store.pathOf(note)!).existsSync(), isTrue);
      expect(
        [for (final action in row.more) action.label],
        ['Copy note', 'Show in folder', 'Delete note'],
      );
      expect((row.more[1] as ShowInFolder).path, store.pathOf(note));
    });

    test(
      'a note whose file will not go stays listed',
      // Windows will not delete a file another program holds open.
      skip: !Platform.isWindows,
      () {
        final note = store.save(null, 'Shopping')!;
        final held = File(store.pathOf(note)!).openSync();
        addTearDown(held.closeSync);

        store.delete(note);

        expect(store.notes.single.file, note.file);
      },
    );

    test('copying a note takes its file as it is now', () async {
      final note = store.save(null, 'Shopping\nmilk')!;
      // Changed in another editor since it was listed.
      File(store.pathOf(note)!).writeAsStringSync('Shopping\nmilk\nbread');
      final clipboard = FakeClipboard();
      final container = ProviderContainer(
        overrides: [
          noteStoreProvider.overrideWithValue(store),
          clipboardProvider.overrideWithValue(clipboard),
          openerProvider.overrideWithValue(FakeOpener()),
        ],
      );
      addTearDown(container.dispose);

      await container.read(actionRunnerProvider).run(CopyNote(note));

      expect(clipboard.copied, ['Shopping\nmilk\nbread']);
    });

    test('a changed note keeps its file, whatever its title now', () {
      final note = store.save(null, 'Shopping\nmilk')!;
      now = now.add(const Duration(minutes: 1));

      final changed = store.save(note, 'Groceries\nmilk, eggs')!;

      expect(changed.file, 'Shopping.md');
      expect(onDisk('Shopping.md'), 'Groceries\nmilk, eggs');
      expect(files(), ['Shopping.md']);
      expect(store.notes.single.title, 'Groceries');
    });

    test('two notes with one title get two files', () {
      store.save(null, 'Ideas\none');
      final second = store.save(null, 'Ideas\ntwo')!;

      expect(second.file, 'Ideas 2.md');
      expect(files(), ['Ideas 2.md', 'Ideas.md']);
    });

    test('a title no file can have is made into one that can', () {
      expect(
        store.save(null, '# What? A/B: "test".')!.file,
        'What A B test.md',
      );
      expect(store.save(null, '???\nx')!.file, 'Note.md');
      expect(
        store.save(null, 'long ${'word ' * 30}')!.file.length,
        lessThanOrEqualTo(63),
      );
    });

    test('a note with nothing in it is not kept, and an old one goes', () {
      expect(store.save(null, '  \n'), isNull);
      expect(store.notes, isEmpty);

      final note = store.save(null, 'Shopping')!;
      expect(store.save(note, ''), isNull);
      expect(files(), isEmpty);
      expect(store.notes, isEmpty);
    });

    test('deleting removes the file', () {
      final note = store.save(null, 'Shopping')!;

      store.delete(note);

      expect(files(), isEmpty);
      expect(store.notes, isEmpty);
    });

    test('the last changed comes first', () {
      final first = store.save(null, 'First')!;
      now = now.add(const Duration(minutes: 1));
      store.save(null, 'Second');
      expect([for (final n in store.notes) n.title], ['Second', 'First']);

      now = now.add(const Duration(minutes: 1));
      store.save(first, 'First again');
      expect([for (final n in store.notes) n.title], ['First again', 'Second']);
    });

    test('files other apps put in the folder are notes too', () async {
      store.save(null, 'Mine');
      File('${folder.path}/notes/Theirs.md')
          .writeAsStringSync('# Theirs\r\nwritten elsewhere\r\n');
      File('${folder.path}/notes/picture.png').writeAsBytesSync([1, 2, 3]);

      await store.reload();

      expect({for (final n in store.notes) n.title}, {'Mine', 'Theirs'});
      final theirs = store.notes.firstWhere((n) => n.file == 'Theirs.md');
      expect(theirs.text, '# Theirs\nwritten elsewhere\n');
    });

    test('a note is read as it is now, not as it was listed', () {
      final note = store.save(null, 'Shopping\nmilk')!;
      File('${folder.path}/notes/Shopping.md')
          .writeAsStringSync('Shopping\nmilk\neggs');

      expect(store.read(note), 'Shopping\nmilk\neggs');
    });

    test('another folder has other notes', () async {
      store.save(null, 'Here');

      await store.open(Directory('${folder.path}/elsewhere'));

      expect(store.notes, isEmpty);
      store.save(null, 'There');
      expect(File('${folder.path}/elsewhere/There.md').existsSync(), isTrue);
    });
  });

  group('NotesSource', () {
    late NoteStore store;
    late NotesSource source;
    var now = DateTime(2026, 3, 7, 9);

    setUp(() {
      now = DateTime(2026, 3, 7, 9);
      store = NoteStore(memory: true, now: () => now);
      source = NotesSource(store);
      store.save(null, 'Shopping list\nmilk and eggs');
      now = now.add(const Duration(minutes: 1));
      store.save(null, '# Trip to Lisbon\nbook flights');
    });

    List<String> titles(String query) => [
      for (final result in source.search(query)) result.title,
    ];

    test('finds a note by letters of its title', () {
      final result = source.search('lisb').single;

      expect(result.title, 'Trip to Lisbon');
      expect(result.subtitle, 'book flights');
      expect(result.kind, ResultKind.note);
      expect((result.action as EditNote).note!.file, 'Trip to Lisbon.md');
      expect(result.highlights, [8, 9, 10, 11]);
      expect(result.id, 'note:trip to lisbon.md');
      expect(result.exclusive, isFalse);
    });

    test('not by what it says, nor by one letter', () {
      expect(source.search('flights'), isEmpty);
      expect(source.search('s'), isEmpty);
      expect(source.search(''), isEmpty);
    });

    test('sits under files that match in the same way', () {
      // A file's prefix is about 7000; an app's 10000.
      expect(source.search('shop').single.score, inInclusiveRange(6000, 6500));
    });

    test('n and a space offers a new note, then lists the rest', () {
      final results = source.search('n ');

      expect(titles('n '), ['New note', 'Trip to Lisbon', 'Shopping list']);
      expect(results.every((r) => r.exclusive), isTrue);
      final fresh = results.first.action as EditNote;
      expect((fresh.note, fresh.text), (null, ''));
      expect(results.first.remembered, isFalse);
      expect(source.search('n'), isEmpty);
      expect(source.search('no'), isEmpty);
    });

    test('words after n start a note and find those that have them', () {
      final results = source.search('n Eggs and MILK');

      expect(titles('n Eggs and MILK'), [
        'New note: “Eggs and MILK”',
        'Shopping list',
      ]);
      expect((results.first.action as EditNote).text, 'Eggs and MILK');
      expect(titles('n zebra'), ['New note: “zebra”']);
      expect(source.search('n list').last.highlights, [9, 10, 11, 12]);
    });

    test('n words finds what a note says, and shows the line that matched', () {
      final result = source.search('n flights').last;

      expect(result.title, 'Trip to Lisbon');
      expect(result.subtitle, 'book flights');
      expect(result.highlights, isEmpty);
      now = now.add(const Duration(minutes: 1));
      store.save(null, 'Packing\nsocks\nhats\n  more   eggs please\nend');
      expect(source.search('n EGGS')[1].subtitle, 'more eggs please');
      // Words in the title show the note as it always is.
      expect(source.search('n trip').last.subtitle, 'book flights');
    });

    test('notes with the words in their title come before the rest', () {
      now = now.add(const Duration(minutes: 1));
      // Newer, but it has "shopping" only in what it says.
      store.save(null, 'Errands\npost office\nshopping at noon');

      final results = source.search('n shopping');

      expect(
        [for (final r in results) r.title],
        ['New note: “shopping”', 'Shopping list', 'Errands'],
      );
      expect(results[1].subtitle, 'milk and eggs');
      expect(results[2].subtitle, 'shopping at noon');
      expect(results[1].score, greaterThan(results[2].score));
    });

    test('words split between title and text show the line of the rest', () {
      expect(source.search('n lisbon book').last.subtitle, 'book flights');
      expect(source.search('n lisbon book').last.highlights, [
        for (var i = 8; i < 14; i++) i,
      ]);
    });

    test('a long line is shown from near the word', () {
      store.save(null, 'Long\n${'blah ' * 40}needle here ${'tail ' * 40}');

      final line = source.search('n needle').last.subtitle!;

      expect(line, startsWith('…'));
      expect(line, contains('needle here'));
      expect(line, hasLength(80));
    });

    test('a long line with few spaces still shows the word', () {
      final path = 'abcdefghij/' * 10;
      store.save(null, 'Links\nsee https://example.com/${path}needle/x');
      store.save(null, 'Chinese\n见 ${'这是一个很长的句子' * 10}needle 好');
      store.save(null, 'Cells\n${'cell\t' * 30}needle\tdone');

      for (final result in source.search('n needle').skip(1)) {
        expect(result.subtitle, contains('needle'), reason: result.title);
        expect(result.subtitle, startsWith('…'), reason: result.title);
        expect(result.subtitle!.length, lessThanOrEqualTo(80));
      }
      expect(source.search('n needle'), hasLength(4));
    });

    test('a long line is not cut between the halves of an emoji', () {
      store.save(null, 'Emoji\n${'😀' * 60}');

      final line = source.search('n emoji').last.subtitle!;

      expect(line, endsWith('😀…'));
    });

    test('title matches stay above text matches however often opened', () {
      store.save(null, 'Errands\npost office\nshopping at noon');
      now = now.add(const Duration(minutes: 1));
      store.save(null, 'Chores\nshopping for bread');
      store.save(null, 'Shopping for May\ngifts');
      final usage = UsageStore(now: () => now);
      final engine = SearchEngine([source], usage);
      List<String> listed() => [
        for (final section in engine.search('n shopping'))
          for (final result in section.results) result.title,
      ];
      String id(String title) =>
          source.search('n shopping').firstWhere((r) => r.title == title).id;

      for (var i = 0; i < 50; i++) {
        usage.record(id('Errands'), typed: 'n shopping');
        usage.record(id('Shopping list'), typed: 'n shopping');
      }

      // Opening reorders within each group, never across them.
      expect(listed(), [
        'New note: “shopping”',
        'Shopping list',
        'Shopping for May',
        'Errands',
        'Chores',
      ]);
    });

    test('a long note is found by its last line', () {
      store.save(null, 'Big\n${'filler line\n' * 50000}the answer is here');

      expect(source.search('n answer').last.subtitle, 'the answer is here');
    });
  });

  group('in the bar', () {
    late Fakes fakes;
    late ProviderContainer container;
    var now = DateTime(2026, 3, 7, 9);

    BarState state() => container.read(barControllerProvider);
    BarController controller() =>
        container.read(barControllerProvider.notifier);

    Future<void> start() async {
      now = DateTime(2026, 3, 7, 9);
      fakes = Fakes(now: () => now);
      container = ProviderContainer(overrides: fakes.overrides);
      addTearDown(container.dispose);
      await controller().start();
    }

    Future<void> write(String query) async {
      controller().setQuery(query);
      await controller().openSelected();
    }

    test('a note can be copied whole, after the bar has gone', () async {
      await start();
      fakes.notes.save(null, 'Shopping\nmilk\neggs');
      controller().setQuery('n ');
      controller().select(1);
      final note = state().selectedResult!;
      // Kept in memory here, so it has no file to show.
      expect(
        [for (final action in note.more) action.label],
        ['Copy note', 'Delete note'],
      );

      await controller().openSelected(note.more.first);

      expect(fakes.clipboard.copied, ['Shopping\nmilk\neggs']);
      expect(fakes.window.hides, 1);
      expect(fakes.window.pastes, 0);
    });

    test('deleting a note keeps the bar up, on the note after it', () async {
      await start();
      fakes.notes.save(null, 'Older');
      now = now.add(const Duration(minutes: 1));
      fakes.notes.save(null, 'Newer');
      controller().setQuery('n ');
      // Below "New note": Newer, then Older.
      controller().select(1);

      await controller().openSelected(state().selectedResult!.more.last);

      expect([for (final note in fakes.notes.notes) note.title], ['Older']);
      expect(fakes.window.hides, 0);
      expect(state().query, 'n ');
      expect(state().selectedResult!.title, 'Older');
      // Deleting is not using: nothing is left to rank.
      expect(fakes.usage.isEmpty, isTrue);
    });

    test('Enter on "New note" opens it with what was typed', () async {
      await start();

      await write('n buy milk');

      expect(state().page, BarPage.note);
      expect((state().note, state().noteText), (null, 'buy milk'));
      expect(state().query, '');
      expect(fakes.window.hides, 0);
      expect(fakes.notes.notes, isEmpty, reason: 'not kept until left');
    });

    test('leaving keeps the note and goes back to search', () async {
      await start();
      await write('n buy milk');
      controller().noteChanged('buy milk\nand eggs');

      controller().closeNote();

      expect(state().page, BarPage.search);
      expect(fakes.notes.notes.single.text, 'buy milk\nand eggs');
      expect((state().note, state().noteText), (null, ''));
    });

    test('a new note left empty is not kept', () async {
      await start();
      await write('n ');

      controller().closeNote();

      expect(fakes.notes.notes, isEmpty);
    });

    test('a note is found by its title and opened to be changed', () async {
      await start();
      fakes.notes.save(null, 'Shopping\nmilk');

      await write('shopp');
      expect(state().noteText, 'Shopping\nmilk');
      controller().noteChanged('Shopping\nmilk\neggs');
      controller().closeNote();

      expect(fakes.notes.notes.single.text, 'Shopping\nmilk\neggs');
      expect(fakes.notes.notes.single.file, 'Shopping.md');
    });

    test('typing is kept two seconds after it stops', () {
      fakeAsync((async) {
        start();
        async.flushMicrotasks();
        write('n ');
        async.flushMicrotasks();

        controller().noteChanged('Idea');
        async.elapse(const Duration(seconds: 1));
        controller().noteChanged('Idea one');
        async.elapse(const Duration(milliseconds: 1900));
        expect(fakes.notes.notes, isEmpty);

        async.elapse(const Duration(milliseconds: 200));
        expect(fakes.notes.notes.single.text, 'Idea one');
        expect(state().note!.file, 'Idea one.md');

        // More typing goes to the same file.
        controller().noteChanged('Idea one\nand two');
        async.elapse(const Duration(seconds: 3));
        expect(fakes.notes.notes.single.text, 'Idea one\nand two');
        expect(fakes.notes.notes.single.file, 'Idea one.md');
      });
    });

    test('emptying a note only removes it once it is left', () {
      fakeAsync((async) {
        start();
        async.flushMicrotasks();
        fakes.notes.save(null, 'Shopping');
        write('shopp');
        async.flushMicrotasks();

        controller().noteChanged('');
        async.elapse(const Duration(seconds: 3));
        expect(fakes.notes.notes, hasLength(1));

        controller().closeNote();
        expect(fakes.notes.notes, isEmpty);
      });
    });

    test('another window keeps the note and leaves it open', () async {
      await start();
      await write('n buy milk');

      fakes.window.emit(const BarBlurred());

      expect(state().page, BarPage.note);
      expect(fakes.window.hides, 0);
      expect(fakes.notes.notes.single.text, 'buy milk');
    });

    test('the hotkey keeps the note and hides the bar', () async {
      await start();
      await write('n buy milk');

      fakes.window.emit(const BarHotkeyWhileOpen());
      await pumpEventQueue();

      expect(fakes.window.hides, 1);
      expect(state().page, BarPage.search);
      expect(fakes.notes.notes.single.text, 'buy milk');
    });

    test('opening Settings keeps the note first', () async {
      await start();
      await write('n buy milk');

      fakes.window.emit(const SettingsRequested());

      expect(state().page, BarPage.settings);
      expect(fakes.notes.notes.single.text, 'buy milk');
    });

    test('deleting removes the note and goes back to search', () async {
      await start();
      fakes.notes.save(null, 'Shopping');
      await write('shopp');

      controller().deleteNote();

      expect(fakes.notes.notes, isEmpty);
      expect(state().page, BarPage.search);
    });

    test('"New Note" is found by name and offers one', () async {
      await start();
      controller().setQuery('new no');
      expect(state().results.first.title, 'New Note');

      await controller().openSelected();

      expect(state().query, 'n ');
      expect(state().results.single.title, 'New note');
    });
  });

  group('the note page', () {
    late Fakes fakes;
    late ProviderContainer container;

    Future<void> pumpNote(WidgetTester tester, String query) async {
      tester.view.physicalSize = const Size(720, 468);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      fakes = Fakes();
      fakes.notes.save(null, 'Shopping\nmilk');
      container = ProviderContainer(overrides: fakes.overrides);
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const WatsonApp(),
        ),
      );
      final controller = container.read(barControllerProvider.notifier);
      await controller.start();
      fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), query);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
    }

    testWidgets('what is typed is kept when Esc goes back', (tester) async {
      await pumpNote(tester, 'n Call the bank');
      expect(find.text('Call the bank'), findsNWidgets(2));

      await tester.enterText(find.byType(TextField), 'Call the bank\nat nine');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(fakes.notes.notes.first.text, 'Call the bank\nat nine');
      expect(find.text('Save and go back'), findsNothing);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.focusNode!.hasFocus, isTrue);
      expect(fakes.window.hides, 0);
    });

    testWidgets('Delete asks once more before the note goes', (tester) async {
      await pumpNote(tester, 'shopp');
      expect(find.text('milk', findRichText: true), findsNothing);

      await tester.tap(find.text('Delete'));
      await tester.pump();
      expect(fakes.notes.notes, hasLength(1));

      await tester.tap(find.text('Really delete?'));
      await tester.pumpAndSettle();
      expect(fakes.notes.notes, isEmpty);
      expect(find.text('Save and go back'), findsNothing);
    });

    testWidgets('a new note has nothing to delete', (tester) async {
      await pumpNote(tester, 'n ');

      expect(find.text('Delete'), findsNothing);
      expect(find.text('New note'), findsOneWidget);
    });
  });

  test('the notes folder is Watson\'s own until another is chosen', () {
    final fakes = Fakes();
    final container = ProviderContainer(overrides: fakes.overrides);
    addTearDown(container.dispose);

    expect(
      container.read(notesFolderProvider),
      'C:\\data${Platform.pathSeparator}notes',
    );

    container.read(settingsProvider.notifier).setNotesFolder('D:\\Notes');
    expect(container.read(notesFolderProvider), 'D:\\Notes');
    expect(
      Settings.fromJson(fakes.settings.read().toJson()).notesFolder,
      'D:\\Notes',
    );

    container.read(settingsProvider.notifier).setNotesFolder(null);
    expect(
      container.read(notesFolderProvider),
      'C:\\data${Platform.pathSeparator}notes',
    );
    expect(fakes.settings.read().toJson().containsKey('notesFolder'), isFalse);
  });
}
