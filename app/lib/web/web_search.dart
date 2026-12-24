/// A website that can be searched from the bar by typing its keyword
/// and then the words to look for: `g flutter riverpod`. An address
/// without [placeholder] is a quicklink: its keyword alone opens it.
class WebSearch {
  const WebSearch({
    required this.keyword,
    required this.name,
    required this.url,
  });

  /// What a new installation starts with. The first is the one offered
  /// for anything typed.
  static const defaults = [
    WebSearch(
      keyword: 'g',
      name: 'Google',
      url: 'https://www.google.com/search?q={query}',
    ),
    WebSearch(
      keyword: 'ddg',
      name: 'DuckDuckGo',
      url: 'https://duckduckgo.com/?q={query}',
    ),
    WebSearch(
      keyword: 'yt',
      name: 'YouTube',
      url: 'https://www.youtube.com/results?search_query={query}',
    ),
    WebSearch(
      keyword: 'gh',
      name: 'GitHub',
      url: 'https://github.com/search?q={query}',
    ),
    WebSearch(
      keyword: 'wiki',
      name: 'Wikipedia',
      url: 'https://en.wikipedia.org/w/index.php?search={query}',
    ),
  ];

  /// Where the typed words go in [url].
  static const placeholder = '{query}';

  final String keyword;
  final String name;

  /// The address of a results page, with [placeholder] for the words,
  /// or a page to open as it is.
  final String url;

  /// Whether words typed after the keyword go into [url].
  bool get takesWords => url.contains(placeholder);

  /// The search offered for anything typed: the first of [searches]
  /// that takes words, since a quicklink has nowhere to put them.
  static WebSearch? offered(Iterable<WebSearch> searches) {
    for (final search in searches) {
      if (search.takesWords) return search;
    }
    return null;
  }

  /// What is wrong with this entry, in words for the user; null when it
  /// can be used. [others] are the entries it must not clash with.
  ///
  /// [bare] are the keywords that answer alone, as scenes' and
  /// snippets' do. A quicklink answers alone too, so it must not take
  /// one; a search answers only with a space after it, so it may.
  String? problem(
    Iterable<WebSearch> others, {
    Set<String> reserved = const {},
    Set<String> bare = const {},
  }) {
    if (keyword.isEmpty) return 'Give it a keyword to type, such as g.';
    if (keyword.contains(' ')) return 'A keyword cannot contain a space.';
    if (reserved.contains(keyword)) {
      return '“$keyword” already means something in the bar. '
          'Keywords can be changed in Settings.';
    }
    if (others.any((other) => other.keyword == keyword)) {
      return '“$keyword” is already the keyword for another search.';
    }
    if (!takesWords && bare.contains(keyword)) {
      return '“$keyword” is already the keyword for a scene or snippet.';
    }
    if (name.isEmpty) return 'Give it a name, such as Google.';
    final address = Uri.tryParse(url);
    if (address == null ||
        !(address.isScheme('https') || address.isScheme('http')) ||
        address.host.isEmpty) {
      return 'The address must start with https:// or http://.';
    }
    return null;
  }

  /// The address that searches for [terms].
  String urlFor(String terms) =>
      url.replaceAll(placeholder, Uri.encodeQueryComponent(terms));

  Map<String, Object> toJson() => {
    'keyword': keyword,
    'name': name,
    'url': url,
  };

  /// Null when [json] is not an entry this version can use.
  static WebSearch? fromJson(Object? json) {
    if (json is! Map) return null;
    final keyword = json['keyword'];
    final name = json['name'];
    final url = json['url'];
    if (keyword is! String || name is! String || url is! String) return null;
    final search = WebSearch(keyword: keyword, name: name, url: url);
    return search.problem(const []) == null ? search : null;
  }

  @override
  bool operator ==(Object other) =>
      other is WebSearch &&
      other.keyword == keyword &&
      other.name == name &&
      other.url == url;

  @override
  int get hashCode => Object.hash(keyword, name, url);
}
