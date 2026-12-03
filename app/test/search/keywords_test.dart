import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/search/keywords.dart';
import 'package:watson/search/result.dart';
import 'package:watson/snippets/snippet.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/settings.dart';
import 'package:watson/ui/app.dart';
import 'package:watson/web/web_search.dart';

import '../support/fakes.dart';

void main() {
  group('Keywords', () {
    test('are Watson\'s own until one is changed', () {
      const keywords = Keywords();
      expect(keywords.all, {'cb', 'sn', 'sc', 'w', 'f', 'n'});
      expect(keywords.isStandard, isTrue);

      final changed = keywords.change(Keyword.notes, 'nt');
      expect(changed[Keyword.notes], 'nt');
      expect(changed[Keyword.files], 'f');
      expect(changed.isStandard, isFalse);
      expect(changed.change(Keyword.notes, 'n'), keywords);
    });

    test('say what is wrong with a new one', () {
      const keywords = Keywords();
      String? problem(String value) => keywords.problem(
        Keyword.notes,
        value,
        taken: const {'g': 'the web search Google'},
      );

      expect(problem('nt'), isNull);
      expect(problem('n'), isNull, reason: 'its own keyword');
      expect(problem(''), contains('at least one letter'));
      expect(problem('a b'), contains('space'));
      expect(problem('NT'), contains('small letters'));
      expect(problem('f'), '“f” already lists files.');
      expect(
        problem('g'),
        '“g” is already the keyword for the web search Google.',
      );
    });

    test('a keyword given up can be taken by another list', () {
      final keywords = const Keywords().change(Keyword.notes, 'nt');
      expect(keywords.problem(Keyword.files, 'n'), isNull);
    });

    test('survive being saved; nonsense keeps Watson\'s own', () {
      final keywords = const Keywords().change(Keyword.notes, 'nt');
      expect(keywords.toJson(), {'notes': 'nt'});
      expect(Keywords.fromJson(keywords.toJson()), keywords);

      final read = Keywords.fromJson({
        'notes': 'f',
        'files': 'a b',
        'windows': 7,
        'clipboard': 'clip',
      });
      expect(read.all, {'clip', 'sn', 'sc', 'w', 'f', 'n'});
      expect(Keywords.fromJson('nonsense'), const Keywords());
      expect(
        Settings.fromJson(Settings(keywords: keywords).toJson()).keywords,
        keywords,
      );
    });
  });

  group('others give way to them', () {
    test('a web search cannot take the keyword of a list', () {
      const search = WebSearch(
        keyword: 'n',
        name: 'News',
        url: 'https://news.test/?q={query}',
      );
      expect(
        search.problem(const [], reserved: const Keywords().all),
        contains('already means something'),
      );
      final freed = const Keywords().change(Keyword.notes, 'nt');
      expect(search.problem(const [], reserved: freed.all), isNull);
    });

    test('nor can a snippet', () {
      const snippet = Snippet(name: 'A', keyword: 'w', text: 'x');
      expect(
        snippet.problem(const [], reserved: const Keywords().all),
        contains('already means'),
      );
    });
  });

  group('in the bar', () {
    late Fakes fakes;
    late ProviderContainer container;

    BarState state() => container.read(barControllerProvider);
    BarController controller() =>
        container.read(barControllerProvider.notifier);
    List<String> titles(String query) {
      controller().setQuery(query);
      // Watson's own commands are found by name whatever the keywords.
      return [
        for (final result in state().results)
          if (result.kind != ResultKind.command) result.title,
      ];
    }

    Future<void> start(Keywords keywords) async {
      fakes = Fakes()
        ..settings.write(
          Settings(
            webOffer: false,
            keywords: keywords,
            snippets: const [Snippet(name: 'Address', text: '1 High Street')],
          ),
        )
        ..files.files = [r'C:\Users\sam\Documents\plan.txt']
        ..switcher.open = [
          const OpenWindow(id: 1, title: 'Inbox', program: 'Mail', path: ''),
        ];
      fakes.notes.save(null, 'Shopping');
      fakes.history.addText('copied words');
      container = ProviderContainer(overrides: fakes.overrides);
      addTearDown(container.dispose);
      await controller().start();
      fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
      await pumpEventQueue();
    }

    test('each list answers to its changed keyword and not its old', () async {
      await start(
        const Keywords()
            .change(Keyword.notes, 'nt')
            .change(Keyword.files, 'fi')
            .change(Keyword.windows, 'win')
            .change(Keyword.clipboard, 'clip')
            .change(Keyword.snippets, 'snip'),
      );

      expect(titles('nt '), ['New note', 'Shopping']);
      expect(titles('fi '), ['plan.txt']);
      expect(titles('win '), ['Inbox']);
      expect(titles('clip'), ['copied words']);
      expect(titles('snip'), ['Address']);

      for (final old in ['n ', 'f ', 'cb', 'sn']) {
        expect(titles(old), isEmpty, reason: old);
      }
      // Freed from the windows, the letter is the web search's alone.
      expect(titles('w '), ['Search Wikipedia']);
    });

    test('a change takes effect at once, and files stay known', () async {
      await start(const Keywords());
      expect(titles('f '), ['plan.txt']);

      container
          .read(settingsProvider.notifier)
          .setKeywords(const Keywords().change(Keyword.files, 'fi'));

      expect(titles('fi '), ['plan.txt']);
      expect(titles('f '), isEmpty);
      expect(fakes.files.scans, hasLength(1));
    });

    test('a freed letter can open a web search', () async {
      await start(const Keywords().change(Keyword.notes, 'nt'));
      container.read(settingsProvider.notifier).setWebSearches(const [
        WebSearch(
          keyword: 'n',
          name: 'News',
          url: 'https://news.test/?q={query}',
        ),
      ]);

      expect(titles('n flutter'), ['Search News for “flutter”']);
    });

    test('a command says the keyword in use, and types it', () async {
      await start(const Keywords().change(Keyword.notes, 'nt'));
      controller().setQuery('new note');
      expect(state().results.first.subtitle, 'Or type nt and a space');

      await controller().openSelected();

      expect(state().query, 'nt ');
      expect(state().results.first.title, 'New note');
    });
  });

  group('the Keywords page', () {
    late Fakes fakes;
    late ProviderContainer container;

    Future<void> pumpPage(WidgetTester tester) async {
      tester.view.physicalSize = const Size(720, 468);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      fakes = Fakes();
      container = ProviderContainer(overrides: fakes.overrides);
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const WatsonApp(),
        ),
      );
      await container.read(barControllerProvider.notifier).start();
      fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.comma);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keywords'));
      await tester.pumpAndSettle();
    }

    Finder field(Keyword keyword) => find.descendant(
      of: find.byKey(ValueKey('keyword-${keyword.name}'), skipOffstage: false),
      matching: find.byType(TextField, skipOffstage: false),
    );

    testWidgets('a keyword that can be used is kept as it is typed', (
      tester,
    ) async {
      await pumpPage(tester);

      await tester.enterText(field(Keyword.clipboard), 'clip');
      await tester.pump();

      expect(fakes.settings.read().keywords[Keyword.clipboard], 'clip');
    });

    testWidgets('one that cannot is explained, and the old one stays', (
      tester,
    ) async {
      await pumpPage(tester);

      await tester.enterText(field(Keyword.clipboard), 'g');
      await tester.pump();

      expect(
        find.text(
          '“g” is already the keyword for the web search Google. '
          'Still using cb.',
        ),
        findsOneWidget,
      );
      expect(fakes.settings.read().keywords, const Keywords());
    });

    testWidgets('Restore puts back Watson\'s own', (tester) async {
      await pumpPage(tester);
      await tester.enterText(field(Keyword.clipboard), 'clip');
      await tester.pump();

      await tester.ensureVisible(find.text('Restore'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();

      expect(fakes.settings.read().keywords, const Keywords());
      expect(
        tester.widget<TextField>(field(Keyword.clipboard)).controller!.text,
        'cb',
      );
    });
  });
}
