import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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

    test('the ones Watson comes with are all usable', () {
      for (final (i, search) in WebSearch.defaults.indexed) {
        final others = [...WebSearch.defaults]..removeAt(i);
        expect(search.problem(others), isNull, reason: search.name);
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
      expect(entry(url: 'https://x.test/').problem([]), contains('{query}'));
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
        lists: const {'w'},
      );
      expect(shared.search('w '), isEmpty);
      expect(shared.search('w everest'), hasLength(1));
    });

    test('with the offer off, only keywords search', () {
      expect(source(offer: false).search('everest'), isEmpty);
      expect(source(offer: false).search('w everest'), hasLength(1));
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

    test('w and a space is still the open windows', () async {
      await start(const Settings());

      controller().setQuery('w ');

      expect([
        for (final r in state().results) r.title,
      ], isNot(contains('Search Wikipedia')));
    });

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
