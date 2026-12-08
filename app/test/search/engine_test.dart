import 'package:flutter_test/flutter_test.dart';
import 'package:watson/apps/apps_source.dart';
import 'package:watson/search/engine.dart';
import 'package:watson/search/usage.dart';

import '../support/fakes.dart';

void main() {
  Future<(SearchEngine, UsageStore)> engineWith(List<String> apps) async {
    final usage = UsageStore(now: () => DateTime(2026, 12, 1));
    final engine = SearchEngine([AppsSource(FakeAppCatalog(apps))], usage);
    await engine.refresh();
    return (engine, usage);
  }

  List<String> titles(SearchEngine engine, String query) => [
    for (final section in engine.search(query))
      for (final result in section.results) result.title,
  ];

  List<String> headings(SearchEngine engine, String query) => [
    for (final section in engine.search(query)) section.title,
  ];

  test('finds nothing before the first refresh', () {
    final engine = SearchEngine([
      AppsSource(FakeAppCatalog(['Notepad'])),
    ], UsageStore());
    expect(engine.search('note'), isEmpty);
  });

  test('ignores case and surrounding spaces in the query', () async {
    final (engine, _) = await engineWith(['Notepad', 'Paint']);
    expect(titles(engine, '  NOTE '), ['Notepad']);
  });

  test('an empty query lists everything by name', () async {
    final (engine, _) = await engineWith(['Paint', 'calc', 'Notepad']);
    expect(titles(engine, ''), ['calc', 'Notepad', 'Paint']);
  });

  test('an empty query lists the most used first', () async {
    final (engine, usage) = await engineWith(['Calc', 'Notepad', 'Paint']);
    usage.record('app:c:\\apps\\paint.lnk');
    expect(titles(engine, ''), ['Paint', 'Calc', 'Notepad']);
  });

  test('an empty query puts what was opened under Recent, once', () async {
    final (engine, usage) = await engineWith(['Calc', 'Notepad', 'Paint']);
    expect(headings(engine, ''), ['Apps']);

    usage.record('app:c:\\apps\\paint.lnk');

    final sections = engine.search('');
    expect([for (final s in sections) s.title], ['Recent', 'Apps']);
    expect([for (final r in sections[0].results) r.title], ['Paint']);
    expect([for (final r in sections[1].results) r.title], ['Calc', 'Notepad']);
  });

  test('Recent holds no more than its limit', () async {
    final names = [for (var i = 0; i < 9; i++) 'App $i'];
    final (engine, usage) = await engineWith(names);
    for (final name in names) {
      usage.record('app:c:\\apps\\${name.toLowerCase()}.lnk');
    }
    expect(
      engine.search('').first.results,
      hasLength(SearchEngine.recentLimit),
    );
  });

  test('a typed query has no Recent heading', () async {
    final (engine, usage) = await engineWith(['Calc', 'Paint']);
    usage.record('app:c:\\apps\\paint.lnk');
    expect(headings(engine, 'pa'), ['Apps']);
  });

  test('results carry the matched letters for highlighting', () async {
    final (engine, _) = await engineWith(['Notepad']);
    expect(engine.search('pad').single.results.single.highlights, [4, 5, 6]);
  });

  test('usage decides between matches of the same kind', () async {
    final (engine, usage) = await engineWith(['Code', 'Code Runner']);
    expect(titles(engine, 'co').first, 'Code');

    usage.record('app:c:\\apps\\code runner.lnk');
    expect(titles(engine, 'co').first, 'Code Runner');
  });

  test('usage never lifts a weaker kind of match over a prefix', () async {
    final (engine, usage) = await engineWith(['Code', 'Visual Studio Code']);
    for (var i = 0; i < 100; i++) {
      usage.record('app:c:\\apps\\visual studio code.lnk', typed: 'code');
    }
    expect(titles(engine, 'code').first, 'Code');
  });

  test('what was opened after the same start comes first', () async {
    final (engine, usage) = await engineWith(['Calendar', 'Chrome']);
    const chrome = 'app:c:\\apps\\chrome.lnk';
    const calendar = 'app:c:\\apps\\calendar.lnk';
    // Chrome is used most, but from Recent, with nothing typed.
    for (var i = 0; i < 10; i++) {
      usage.record(chrome);
    }
    expect(titles(engine, 'c').first, 'Chrome');

    for (var i = 0; i < 3; i++) {
      usage.record(calendar, typed: 'Cal');
    }

    expect(titles(engine, 'c').first, 'Calendar');
    expect(titles(engine, 'ca').first, 'Calendar');
    // Nothing was learned after "ch": use alone decides.
    expect(titles(engine, 'ch').first, 'Chrome');
  });

  test('with ranking by use off, nothing learned counts either', () async {
    final usage = UsageStore(now: () => DateTime(2026, 12, 1));
    final engine = SearchEngine(
      [
        AppsSource(FakeAppCatalog(['Calc', 'Chrome'])),
      ],
      usage,
      rankByUse: false,
    );
    await engine.refresh();
    for (var i = 0; i < 5; i++) {
      usage.record('app:c:\\apps\\chrome.lnk', typed: 'c');
    }

    expect(titles(engine, 'c').first, 'Calc');
  });

  test('returns at most the limit', () async {
    final (engine, _) = await engineWith([
      for (var i = 0; i < SearchEngine.limit + 20; i++) 'App $i',
    ]);
    expect(titles(engine, 'app'), hasLength(SearchEngine.limit));
  });
}
