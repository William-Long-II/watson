/// What pressing Enter on a result does.
sealed class ResultAction {
  const ResultAction();

  /// The verb shown beside the Enter key, such as "Open".
  String get label;
}

/// Opens a file, shortcut or folder the way File Explorer would.
final class OpenPath extends ResultAction {
  const OpenPath(this.path);
  final String path;

  @override
  String get label => 'Open';
}

/// Opens a web address in the default browser.
final class OpenUrl extends ResultAction {
  const OpenUrl(this.url, {required this.label});
  final String url;

  @override
  final String label;
}

/// Puts text on the clipboard.
final class CopyText extends ResultAction {
  const CopyText(this.text);
  final String text;

  @override
  String get label => 'Copy';
}

enum ResultKind {
  app('Apps'),
  calculator('Calculator'),
  web('Web');

  const ResultKind(this.sectionTitle);

  /// The heading results of this kind are listed under.
  final String sectionTitle;
}

/// One row in the bar.
class SearchResult {
  const SearchResult({
    required this.id,
    required this.title,
    required this.kind,
    required this.action,
    required this.score,
    this.subtitle,
    this.highlights = const [],
    this.iconPath,
    this.remembered = true,
  });

  /// Stable across runs; usage counts are kept under it.
  final String id;
  final String title;

  /// Quieter text after the title, such as the folder an app is in.
  final String? subtitle;
  final ResultKind kind;
  final ResultAction action;

  /// How well the title matched the query; see `FuzzyMatch.score`.
  final int score;

  /// Indexes into [title] of the characters the query matched.
  final List<int> highlights;

  /// The file whose shell icon represents this result, if any.
  final String? iconPath;

  /// Whether opening this counts towards usage. False for answers,
  /// which are never the same thing twice.
  final bool remembered;
}

/// Results under one heading.
class ResultSection {
  const ResultSection(this.title, this.results);
  final String title;
  final List<SearchResult> results;
}
