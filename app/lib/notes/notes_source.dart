import '../search/fuzzy.dart';
import '../search/result.dart';
import '../search/source.dart';
import 'note_store.dart';

/// Notes, matched by title. `n` and a space offers a new one and lists
/// the rest, the last changed first; `n words` starts a note with the
/// words and lists the notes that have them anywhere.
class NotesSource implements SearchSource {
  NotesSource(this._store, {this.keyword = 'n'});

  final String keyword;

  /// The most rows notes take among other results.
  static const shown = 5;

  /// The most notes under [keyword].
  static const listed = 50;

  /// Taken off a match score, so a note sits under apps, windows and
  /// files that matched in the same way.
  static const _behind = 3500;

  static const _newScore = 13000;
  static const _listScore = 12000;

  final NoteStore _store;

  /// The store reads its folder; see `BarController`.
  @override
  Future<void> refresh() async {}

  static final _spaces = RegExp(r'\s+');

  @override
  List<SearchResult> search(String query) {
    final typed = query.trimLeft();
    if (typed.toLowerCase().startsWith('$keyword ')) {
      return _list(typed.substring(keyword.length).trim());
    }
    final words = typed.trim().toLowerCase();
    // One letter is in nearly every title.
    if (words.length < 2) return const [];

    final results = <SearchResult>[];
    for (final note in _store.notes) {
      final title = note.title.toLowerCase();
      if (!title.contains(words)) continue;
      final match = fuzzyMatch(words, title)!;
      results.add(
        _result(note, match.score - _behind, highlights: match.positions),
      );
    }
    results.sort((a, b) => b.score.compareTo(a.score));
    return results.length > shown ? results.sublist(0, shown) : results;
  }

  List<SearchResult> _list(String wanted) {
    final words = wanted.isEmpty
        ? const <String>[]
        : wanted.toLowerCase().split(_spaces);
    final results = [
      SearchResult(
        id: 'note:new',
        title: wanted.isEmpty ? 'New note' : 'New note: “$wanted”',
        subtitle: wanted.isEmpty ? 'Or type what it says' : null,
        kind: ResultKind.note,
        action: EditNote(text: wanted),
        score: _newScore,
        remembered: false,
        exclusive: true,
      ),
    ];
    var index = 0;
    for (final note in _store.notes) {
      if (!words.every(note.key.contains)) continue;
      final title = note.title.toLowerCase();
      final lit = <int>{};
      for (final word in words) {
        final at = title.indexOf(word);
        for (var i = 0; at >= 0 && i < word.length; i++) {
          lit.add(at + i);
        }
      }
      results.add(
        _result(
          note,
          _listScore - index,
          highlights: lit.toList()..sort(),
          exclusive: true,
        ),
      );
      if (++index >= listed) break;
    }
    return results;
  }

  SearchResult _result(
    Note note,
    int score, {
    List<int> highlights = const [],
    bool exclusive = false,
  }) {
    return SearchResult(
      id: 'note:${note.file.toLowerCase()}',
      title: note.title,
      subtitle: note.preview,
      kind: ResultKind.note,
      action: EditNote(note: note),
      score: score,
      highlights: highlights,
      exclusive: exclusive,
      more: [
        CopyNote(note),
        if (_store.pathOf(note) case final path?) ShowInFolder(path),
        ForgetNote(note),
      ],
    );
  }
}
