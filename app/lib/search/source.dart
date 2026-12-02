import 'result.dart';

/// One kind of thing the bar can find: apps, files, snippets and so on.
///
/// [search] runs on every keystroke, on the UI thread, so it must answer
/// from memory. Anything slow (reading disk, asking the OS) belongs in
/// [refresh], which fills the snapshot [search] reads.
abstract interface class SearchSource {
  /// Every result matching [query], which is trimmed and lower case. An
  /// empty query asks for what to show before the user types.
  List<SearchResult> search(String query);

  /// Rebuilds this source's snapshot.
  Future<void> refresh();
}
