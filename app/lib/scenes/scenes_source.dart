import '../search/fuzzy.dart';
import '../search/result.dart';
import '../search/shorten.dart';
import '../search/source.dart';
import 'scene.dart';

/// Finds scenes by name or keyword, and lists them all when the query
/// starts with [keyword] and a space.
class ScenesSource implements SearchSource {
  ScenesSource(
    this.scenes, {
    this.keyword = 'sc',
    bool Function(Scene)? closable,
  }) : _closable = closable ?? _never;

  final String keyword;

  /// Whether a run of a scene left windows that closing it would close.
  final bool Function(Scene) _closable;

  static bool _never(Scene scene) => false;

  /// A scene's own keyword, typed whole, is what the user meant: above
  /// any app, under a web search keyword.
  static const keywordScore = 14000;

  /// The list under [keyword], in the user's order.
  static const listScore = 12000;

  /// A name must match at least this well. Scattered letters would put
  /// a scene under almost anything typed.
  static const _weakest = 3000;

  final List<Scene> scenes;

  @override
  Future<void> refresh() async {}

  @override
  List<SearchResult> search(String query) {
    final typed = query.trimLeft().toLowerCase();
    if (typed.startsWith('$keyword ')) {
      return _list(typed.substring(keyword.length).trim());
    }
    final words = typed.trim();
    if (words.isEmpty) return const [];

    final results = <SearchResult>[];
    for (final scene in scenes) {
      if (scene.keyword == words) {
        results.add(_result(scene, keywordScore));
        continue;
      }
      final match = fuzzyMatch(words, scene.name.toLowerCase());
      if (match == null || match.score < _weakest) continue;
      // One under an app that matches as well.
      results.add(_result(scene, match.score - 1, highlights: match.positions));
    }
    return results;
  }

  List<SearchResult> _list(String wanted) {
    final results = <SearchResult>[];
    for (final (index, scene) in scenes.indexed) {
      var highlights = const <int>[];
      if (wanted.isNotEmpty) {
        final at = scene.name.toLowerCase().indexOf(wanted);
        if (at >= 0) {
          highlights = [for (var i = 0; i < wanted.length; i++) at + i];
        } else if (!scene.keyword.contains(wanted) &&
            !scene.steps.any((step) => step.toLowerCase().contains(wanted))) {
          continue;
        }
      }
      results.add(
        _result(
          scene,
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
          id: 'scene:none',
          title: wanted.isEmpty ? 'No scenes yet' : 'No scene has “$wanted”',
          subtitle: wanted.isEmpty ? 'Add some in Settings' : null,
          kind: ResultKind.scene,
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
    Scene scene,
    int score, {
    List<int> highlights = const [],
    bool exclusive = false,
  }) {
    final opens = scene.steps.join(', ');
    return SearchResult(
      id: 'scene:${scene.name.toLowerCase()}',
      title: scene.name,
      subtitle: [
        if (scene.keyword.isNotEmpty) scene.keyword,
        shorten(opens, 80),
      ].join(' · '),
      kind: ResultKind.scene,
      action: RunScene(scene),
      more: [if (_closable(scene)) CloseScene(scene)],
      score: score,
      highlights: highlights,
      exclusive: exclusive,
    );
  }
}
