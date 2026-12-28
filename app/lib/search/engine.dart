import 'result.dart';
import 'source.dart';
import 'usage.dart';

/// Asks every source and orders what comes back.
class SearchEngine {
  SearchEngine(this._sources, this._usage, {this.rankByUse = true});

  /// The most rows the bar is given for one query.
  static const limit = 50;

  /// The most rows under "Recent" before the user types.
  static const recentLimit = 5;

  /// The most that usage can add to a match score. Less than the gap
  /// between match bands, so a well-used substring match never passes a
  /// prefix match.
  static const maxUsageBonus = 500;

  final List<SearchSource> _sources;
  final UsageStore _usage;

  /// When false, use is still counted but changes nothing in the list.
  final bool rankByUse;

  Future<void> refresh() =>
      Future.wait([for (final s in _sources) s.refresh()]);

  /// Results for [query], best first, under their headings.
  ///
  /// With no query, what the user opens most comes first under "Recent"
  /// and everything else follows by name.
  List<ResultSection> search(String query) {
    // Sources get the words as typed: a web search keeps their case,
    // and a space after a keyword says the keyword is finished.
    final normalized = query.trimLeft();
    final ranked = <_Ranked>[];
    final learnedFor = _usage.weightsAfter(normalized);
    for (final source in _sources) {
      for (final result in source.search(normalized)) {
        // What was opened after this same start, when anything was;
        // otherwise what is opened most.
        final weight = !rankByUse
            ? 0.0
            : learnedFor?.call(result.id) ?? _usage.weight(result.id);
        final bonus = (weight * 100).clamp(0, maxUsageBonus).round();
        ranked.add(_Ranked(result, result.score + bonus, weight));
      }
    }
    if (ranked.any((r) => r.result.exclusive)) {
      ranked.retainWhere((r) => r.result.exclusive);
    }
    ranked.sort((a, b) {
      final byRank = b.rank.compareTo(a.rank);
      if (byRank != 0) return byRank;
      final byWeight = b.weight.compareTo(a.weight);
      if (byWeight != 0) return byWeight;
      return a.result.title.toLowerCase().compareTo(
        b.result.title.toLowerCase(),
      );
    });

    // A plain word never puts a symbol first, even with nothing else
    // to list (the web offer turned off): only `:` does.
    if (!normalized.startsWith(':') &&
        ranked.firstOrNull?.result.kind == ResultKind.emoji) {
      ranked.removeWhere((r) => r.result.kind == ResultKind.emoji);
    }

    final sections = <ResultSection>[];
    var rest = ranked.take(limit).toList();
    if (normalized.isEmpty) {
      final recent = rest.where((r) => r.weight > 0).take(recentLimit).toList();
      if (recent.isNotEmpty) {
        sections.add(
          ResultSection('Recent', [for (final r in recent) r.result]),
        );
        rest = rest.where((r) => !recent.contains(r)).toList();
      }
    }
    // Kinds appear in the order of their best result.
    final byKind = <ResultKind, List<SearchResult>>{};
    for (final r in rest) {
      byKind.putIfAbsent(r.result.kind, () => []).add(r.result);
    }
    for (final MapEntry(:key, :value) in byKind.entries) {
      sections.add(ResultSection(key.sectionTitle, value));
    }
    return sections;
  }
}

class _Ranked {
  const _Ranked(this.result, this.rank, this.weight);
  final SearchResult result;
  final int rank;
  final double weight;
}
