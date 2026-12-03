/// How well a query matched a target, and where.
class FuzzyMatch {
  const FuzzyMatch(this.score, this.positions);

  /// Higher is better. Scores fall in bands, so a whole class of match
  /// always beats the next: a prefix (about 10000), a substring at a
  /// word start (8000), any substring (6000), then scattered letters
  /// (about 1000).
  final int score;

  /// Indexes into the target of the characters that matched, ascending.
  final List<int> positions;
}

/// Matches [query] against [target], or returns null when the query's
/// letters do not appear in order. Both must already be lower case.
FuzzyMatch? fuzzyMatch(String query, String target) {
  if (query.isEmpty) return const FuzzyMatch(0, []);
  if (query.length > target.length) return null;

  if (target.startsWith(query)) {
    return FuzzyMatch(10000 - target.length, _run(0, query.length));
  }

  final at = target.indexOf(query);
  if (at >= 0) {
    final band = _isWordStart(target, at) ? 8000 : 6000;
    return FuzzyMatch(band - at - target.length, _run(at, query.length));
  }

  // Reaching for initials can pass the only place a later letter is:
  // "nts" in "notes.txt" would take the t of "txt". Then the letters
  // are taken where they first come.
  return _scattered(query, target, initials: true) ??
      _scattered(query, target, initials: false);
}

FuzzyMatch? _scattered(String query, String target, {required bool initials}) {
  var score = 0;
  var from = 0;
  var previous = -2;
  final positions = <int>[];
  for (var i = 0; i < query.length; i++) {
    final unit = query.codeUnitAt(i);
    // Prefer the next word start that has this letter, so "vsc" finds
    // "visual studio code" by its initials.
    var hit = -1;
    for (var j = from; j < target.length; j++) {
      if (target.codeUnitAt(j) != unit) continue;
      if (hit < 0) hit = j;
      if (!initials) break;
      if (_isWordStart(target, j)) {
        hit = j;
        break;
      }
      if (j == previous + 1) break;
    }
    if (hit < 0) return null;
    if (_isWordStart(target, hit)) score += 300;
    if (hit == previous + 1) score += 200;
    score -= hit - from;
    positions.add(hit);
    previous = hit;
    from = hit + 1;
  }
  return FuzzyMatch(1000 + score - target.length, positions);
}

List<int> _run(int start, int length) => [
  for (var i = start; i < start + length; i++) i,
];

bool _isWordStart(String s, int i) {
  if (i == 0) return true;
  final before = s.codeUnitAt(i - 1);
  return before == 0x20 || before == 0x2d || before == 0x5f || before == 0x2e;
}
