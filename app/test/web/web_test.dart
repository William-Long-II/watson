import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/search/keywords.dart';
import 'package:watson/search/result.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/settings.dart';
import 'package:watson/web/web_search.dart';
import 'package:watson/web/web_source.dart';

import '../support/fakes.dart';

void main() {
  group('WebSearch', () {
    const google = WebSearch(
      keyword: 'g',
      name: 'Google',
      url: 'https://www.google.com/search?q={query}',
    );

    test('puts the words in the address, escaped', () {
      expect(
        google.urlFor('C# & .NET 100%'),
        'https://www.google.com/search?q=C%23+%26+.NET+100%25',
      );
    });

    test('the ones Watson comes with are all usable, by their keyword', () {
      for (final (i, search) in WebSearch.defaults.indexed) {
        final others = [...WebSearch.defaults]..removeAt(i);
        expect(
          search.problem(others, reserved: const Keywords().all),
          isNull,
          reason: search.name,
        );
      }
    });

    test('says what is wrong with an entry', () {
      WebSearch entry({
        String keyword = 'x',
        String name = 'X',
        String url = 'https://x.test/?q={query}',
      }) => WebSearch(keyword: keyword, name: name, url: url);

      expect(entry().problem([google]), isNull);
      expect(entry(keyword: '').problem([]), contains('keyword'));
      expect(entry(keyword: 'a b').problem([]), contains('space'));
      expect(entry(keyword: 'g').problem([google]), contains('already'));
      expect(entry(name: '').problem([]), contains('name'));
      expect(entry(url: 'x.test/?q={query}').problem([]), contains('https://'));
      // No words to put in: a quicklink, opened as it is.
      expect(entry(url: 'https://x.test/').problem([]), isNull);
      expect(entry(url: 'https://x.test/').takesWords, isFalse);
      expect(
        entry(keyword: 'g', url: 'https://x.test/').problem([google]),
        contains('already'),
      );
    });

    test('a quicklink may not take a scene\'s or snippet\'s keyword, '
        'and a search may', () {
      const quicklink = WebSearch(
        keyword: 'mail',
        name: 'Mail',
        url: 'https://mail.example.com/inbox',
      );
      const search = WebSearch(
        keyword: 'mail',
        name: 'Mail',
        url: 'https://mail.example.com/search?q={query}',
      );

      expect(
        quicklink.problem([], bare: {'mail'}),
        '“mail” is already the keyword for a scene or snippet.',
      );
      expect(quicklink.problem([], bare: {'notes'}), isNull);
      // A search answers only with a space after its keyword, so the
      // scene keeps the keyword alone.
      expect(search.problem([], bare: {'mail'}), isNull);
    });

    test('comes back from its own JSON, and bad JSON is refused', () {
      expect(WebSearch.fromJson(google.toJson()), google);
      expect(WebSearch.fromJson({'keyword': 'g'}), isNull);
      expect(
        WebSearch.fromJson({'keyword': 'g', 'name': 'G', 'url': 'nope'}),
        isNull,
      );
    });
  });

  group('WebSource', () {
    WebSource source({bool offer = true}) =>
        WebSource(searches: WebSearch.defaults, offerForAnything: offer);

    String url(SearchResult result) => (result.action as OpenUrl).url;

    test('a keyword and words search that site, above any app', () {
      final result = source().search('yt Lofi Beats').single;
      expect(result.title, 'Search YouTube for “Lofi Beats”');
      expect(url(result), contains('search_query=Lofi+Beats'));
      expect(result.score, WebSource.meantScore);
      expect(result.action.label, 'Search');
    });

    test('the keyword may be typed in capitals', () {
      expect(source().search('GH watson').single.title, contains('GitHub'));
    });

    test('anything else is offered to the first site, last of all', () {
      final result = source().search('how tall is everest').single;
      expect(result.title, 'Search Google for “how tall is everest”');
      expect(result.score, WebSource.offerScore);
      // Tab makes the search the one asked for by keyword.
      expect(result.completion, 'g how tall is everest');
      expect(source().search('g everest').single.completion, isNull);
    });

    test('a keyword with nothing after it is just words', () {
      expect(source().search('yt').single.title, 'Search Google for “yt”');
    });

    test('a keyword and its space say whose it is before any word', () {
      final result = source().search('gh ').single;
      expect(result.title, 'Search GitHub');
      expect(result.subtitle, contains('open github.com'));
      expect(url(result), 'https://github.com');
      expect(result.action.label, 'Open');
      expect(result.score, WebSource.meantScore);
      expect(result.exclusive, isTrue);
      expect(result.remembered, isFalse);

      expect(source().search('GH  ').single.title, 'Search GitHub');
    });

    test('a word that is no keyword is still just words with a space', () {
      expect(
        source().search('paint ').single.title,
        'Search Google for “paint”',
      );
    });

    test('a list of Watson\'s own keeps its keyword', () {
      final shared = WebSource(
        searches: WebSearch.defaults,
        offerForAnything: false,
        lists: const {'wiki'},
      );
      expect(shared.search('wiki '), isEmpty);
      expect(shared.search('wiki everest'), hasLength(1));
    });

    test('with the offer off, only keywords search', () {
      expect(source(offer: false).search('everest'), isEmpty);
      expect(source(offer: false).search('wiki everest'), hasLength(1));
    });

    test('a full address opens as typed', () {
      final result = source().search('https://Example.com/Path?x=1').single;
      expect(result.title, 'Open Example.com/Path?x=1');
      expect(url(result), 'https://Example.com/Path?x=1');
      expect(result.score, WebSource.meantScore);
      expect(result.action.label, 'Open');
    });

    test('a bare domain opens over https, ranked under good app matches', () {
      final result = source().search('github.com/flutter').single;
      expect(url(result), 'https://github.com/flutter');
      expect(result.score, WebSource.likelyScore);
    });

    test('file names and plain words are not addresses', () {
      for (final text in ['notes.txt', 'setup.exe', 'notepad', 'a.b c']) {
        final results = source(offer: false).search(text);
        expect(results, isEmpty, reason: text);
      }
    });

    group('a quicklink', () {
      const mail = WebSearch(
        keyword: 'mail',
        name: 'Mail',
        url: 'https://mail.example.com/inbox',
      );
      final quick = WebSource(
        searches: const [mail, ...WebSearch.defaults],
        offerForAnything: true,
      );

      test('opens by its keyword alone, above any app', () {
        final result = quick.search('Mail').single;
        expect(result.title, 'Open Mail');
        expect(result.subtitle, 'mail.example.com');
        expect(url(result), 'https://mail.example.com/inbox');
        expect(result.action.label, 'Open');
        expect(result.score, WebSource.meantScore);
        expect(result.exclusive, isFalse);
        expect(result.remembered, isFalse);
      });

      test('with its space, it is all that is shown', () {
        expect(quick.search('mail ').single.exclusive, isTrue);
      });

      test('takes no words, so words after it are just words', () {
        expect(
          quick.search('mail from Ann').single.title,
          'Search Google for “mail from Ann”',
        );
      });

      test('first in the list, it leaves the offer to the next', () {
        expect(
          quick.search('everest').single.title,
          'Search Google for “everest”',
        );
        expect(WebSearch.offered(const [mail]), isNull);
        expect(
          WebSource(
            searches: const [mail],
            offerForAnything: true,
          ).search('everest'),
          isEmpty,
        );
      });

      test('gives way to a list of Watson\'s own', () {
        final shared = WebSource(
          searches: const [mail],
          offerForAnything: false,
          lists: const {'mail'},
        );
        expect(shared.search('mail'), isEmpty);
      });
    });

    test('has nothing for an empty query', () {
      expect(source().search('  '), isEmpty);
    });
  });

  group('in the bar', () {
    late Fakes fakes;
    late ProviderContainer container;

    BarState state() => container.read(barControllerProvider);
    BarController controller() =>
        container.read(barControllerProvider.notifier);

    Future<void> start(Settings settings) async {
      fakes = Fakes(apps: ['GitHub Desktop', 'Paint'])
        ..settings.write(settings);
      container = ProviderContainer(overrides: fakes.overrides);
      addTearDown(container.dispose);
      await controller().start();
    }

    test('apps come first and the web offer last', () async {
      await start(const Settings());

      controller().setQuery('paint');

      expect([for (final s in state().sections) s.title], ['Apps', 'Web']);
      expect(state().results.last.title, 'Search Google for “paint”');
    });

    test('a keyword search leads, and Enter opens it unremembered', () async {
      await start(const Settings());

      controller().setQuery('gh Watson Launcher');
      expect(state().sections.first.title, 'Web');
      await controller().openSelected();

      expect(fakes.opener.opened, [
        'https://github.com/search?q=Watson+Launcher',
      ]);
      expect(fakes.usage.isEmpty, isTrue);
    });

    test('the keyword and a space show its search alone', () async {
      await start(const Settings());

      controller().setQuery('gh');
      expect(state().results.first.title, 'GitHub Desktop');

      controller().setQuery('gh ');
      expect([for (final r in state().results) r.title], ['Search GitHub']);
      await controller().openSelected();

      expect(fakes.opener.opened, ['https://github.com']);
    });

    test(
      'a saved quicklink opens when Enter is pressed on its keyword',
      () async {
        const mail = WebSearch(
          keyword: 'mail',
          name: 'Mail',
          url: 'https://mail.example.com/inbox',
        );
        final saved = Settings.fromJson(
          const Settings(webSearches: [mail]).toJson(),
        );
        expect(saved.webSearches, [mail]);
        await start(saved);

        controller().setQuery('mail');
        expect(state().results.first.title, 'Open Mail');
        await controller().openSelected();

        expect(fakes.opener.opened, ['https://mail.example.com/inbox']);
        expect(fakes.usage.isEmpty, isTrue);
      },
    );

    test('nothing is offered before the user types', () async {
      await start(const Settings());
      expect([for (final s in state().sections) s.title], ['Apps']);
    });

    test('a search removed in Settings stops answering', () async {
      await start(const Settings(webOffer: false));
      container.read(settingsProvider.notifier).setWebSearches([
        for (final search in WebSearch.defaults)
          if (search.keyword != 'gh') search,
      ]);

      controller().setQuery('gh watson');

      expect(state().results, isEmpty);
    });

    test('searches and the offer survive a save and load', () {
      const mine = WebSearch(
        keyword: 'so',
        name: 'Stack Overflow',
        url: 'https://stackoverflow.com/search?q={query}',
      );
      final json = const Settings(
        webSearches: [mine],
        webOffer: false,
      ).toJson();

      final loaded = Settings.fromJson(json);
      expect(loaded.webSearches, [mine]);
      expect(loaded.webOffer, isFalse);
      expect(Settings.fromJson(const {}).webSearches, WebSearch.defaults);
    });
  });
}
