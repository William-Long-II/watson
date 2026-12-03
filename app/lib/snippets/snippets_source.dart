import '../search/fuzzy.dart';
import '../search/result.dart';
import '../search/source.dart';
import 'snippet.dart';

/// Finds snippets by name or keyword, and lists them all when the query
/// starts with [keyword]: `sn`, or `sn words` for those containing the
/// words.
class SnippetsSource implements SearchSource {
  SnippetsSource(this.snippets, {this.keyword = 'sn'});

  final String keyword;

  /// A snippet's own keyword, typed whole, is what the user meant: above
  /// any app, under a web search keyword.
  static const keywordScore = 14000;

  /// The list under [keyword], in the user's order.
  static const listScore = 12000;

  /// A name must match at least this well. Scattered letters would put
  /// a snippet under almost anything typed.
  static const _weakest = 3000;

  final List<Snippet> snippets;

  @override
  Future<void> refresh() async {}

  @override
  List<SearchResult> search(String query) {
    final typed = query.trim().toLowerCase();
    if (typed.isEmpty) return const [];
    if (typed == keyword || typed.startsWith('$keyword ')) {
      return _list(typed.substring(keyword.length).trim());
    }

    final results = <SearchResult>[];
    for (final snippet in snippets) {
      if (snippet.keyword == typed) {
        results.add(_result(snippet, keywordScore));
        continue;
      }
      final match = fuzzyMatch(typed, snippet.name.toLowerCase());
      if (match == null || match.score < _weakest) continue;
      // One under an app that matches as well.
      results.add(
        _result(snippet, match.score - 1, highlights: match.positions),
      );
    }
    return results;
  }

  List<SearchResult> _list(String wanted) {
    final results = <SearchResult>[];
    for (final (index, snippet) in snippets.indexed) {
      var highlights = const <int>[];
      if (wanted.isNotEmpty) {
        final at = snippet.name.toLowerCase().indexOf(wanted);
        if (at >= 0) {
          highlights = [for (var i = 0; i < wanted.length; i++) at + i];
        } else if (!snippet.keyword.contains(wanted) &&
            !snippet.text.toLowerCase().contains(wanted)) {
          continue;
        }
      }
      results.add(
        _result(
          snippet,
          listScore - index,
          highlights: highlights,
          exclusive: true,
        ),
      );
    }
    if (results.isEmpty) {
      // Say so, or the keyword looks as if it did nothing.
      results.add(
        SearchResult(
          id: 'snippet:none',
          title: wanted.isEmpty
              ? 'No snippets yet'
              : 'No snippet contains “$wanted”',
          subtitle: wanted.isEmpty ? 'Add some in Settings' : null,
          kind: ResultKind.snippet,
          action: const NoAction(),
          score: listScore,
          remembered: false,
          exclusive: true,
        ),
      );
    }
    return results;
  }

  SearchResult _result(
    Snippet snippet,
    int score, {
    List<int> highlights = const [],
    bool exclusive = false,
  }) {
    return SearchResult(
      id: 'snippet:${snippet.name.toLowerCase()}',
      title: snippet.name,
      subtitle: [
        if (snippet.keyword.isNotEmpty) snippet.keyword,
        _preview(snippet.text),
      ].join(' · '),
      kind: ResultKind.snippet,
      action: PasteSnippet(snippet.text),
      score: score,
      highlights: highlights,
      exclusive: exclusive,
    );
  }

  static final _whitespace = RegExp(r'\s+');

  /// [text] on one line and short enough for a row.
  static String _preview(String text) {
    final line = text.trim().replaceAll(_whitespace, ' ');
    return line.length <= 80 ? line : '${line.substring(0, 79)}…';
  }
}
