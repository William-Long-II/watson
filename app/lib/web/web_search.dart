/// A website that can be searched from the bar by typing its keyword
/// and then the words to look for: `g flutter riverpod`.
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

  /// The address of a results page, with [placeholder] for the words.
  final String url;

  /// What is wrong with this entry, in words for the user; null when it
  /// can be used. [others] are the entries it must not clash with.
  String? problem(
    Iterable<WebSearch> others, {
    Set<String> reserved = const {},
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
    if (name.isEmpty) return 'Give it a name, such as Google.';
    final address = Uri.tryParse(url);
    if (address == null ||
        !(address.isScheme('https') || address.isScheme('http')) ||
        address.host.isEmpty) {
      return 'The address must start with https:// or http://.';
    }
    if (!url.contains(placeholder)) {
      return 'Put $placeholder in the address where the words go.';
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
