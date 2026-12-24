import '../search/result.dart';
import '../search/source.dart';
import 'web_search.dart';

/// Offers to search the web, or to open an address that was typed.
class WebSource implements SearchSource {
  WebSource({
    required this.searches,
    required this.offerForAnything,
    this.lists = const {},
  });

  /// The keywords of Watson's own lists. One of these and a space is
  /// that list, whatever search shares the letters.
  final Set<String> lists;

  /// The sites that can be searched, in the user's order.
  final List<WebSearch> searches;

  /// Whether [WebSearch.offered] is offered for every query.
  final bool offerForAnything;

  /// A keyword search or a full address is what the user meant, so it
  /// goes above any app. Under the calculator, which is surer still.
  static const meantScore = 15000;

  /// A bare `name.tld` is probably an address but may be a file or an
  /// app, so app names that contain it come first.
  static const likelyScore = 5500;

  /// Last: below the weakest app match.
  static const offerScore = 100;

  @override
  Future<void> refresh() async {}

  @override
  List<SearchResult> search(String query) {
    final typed = query.trimLeft();
    final text = typed.trim();
    if (text.isEmpty) return const [];

    final spaced = typed.length > text.length;
    if (!lists.contains(text.toLowerCase())) {
      for (final search in searches) {
        if (search.keyword != text.toLowerCase()) continue;
        // A quicklink's keyword opens it, with or without its space.
        if (!search.takesWords) return [_quicklink(search, spaced)];
        // A keyword and its space, with the words still to come: say
        // whose keyword it is now, not at the first letter.
        if (spaced) return [_ready(search)];
      }
    }
    final results = <SearchResult>[];

    final space = text.indexOf(' ');
    if (space > 0) {
      final keyword = text.substring(0, space).toLowerCase();
      final terms = text.substring(space + 1).trim();
      for (final search in searches) {
        if (search.keyword != keyword || terms.isEmpty) continue;
        if (!search.takesWords) continue; // A quicklink has no words.
        results.add(_searchResult(search, terms, meantScore));
      }
    }

    final address = _address(text);
    if (address != null) {
      results.add(
        SearchResult(
          id: 'web:open',
          title: 'Open ${address.shown}',
          subtitle: 'In your browser',
          kind: ResultKind.web,
          action: OpenUrl(address.url, label: 'Open'),
          score: address.certain ? meantScore : likelyScore,
          remembered: false,
        ),
      );
    }

    final search = offerForAnything ? WebSearch.offered(searches) : null;
    if (results.isEmpty && search != null) {
      results.add(
        _searchResult(
          search,
          text,
          offerScore,
          completion: '${search.keyword} $text',
        ),
      );
    }
    return results;
  }

  /// The row for a keyword with no words yet. Enter opens the site.
  SearchResult _ready(WebSearch search) {
    final address = Uri.tryParse(search.url);
    final site = address != null && address.host.isNotEmpty
        ? '${address.scheme}://${address.authority}'
        : null;
    return SearchResult(
      id: 'web:${search.keyword}:ready',
      title: 'Search ${search.name}',
      subtitle: site == null
          ? 'Type what to look for'
          : 'Type what to look for, or press Enter to open ${address!.host}',
      kind: ResultKind.web,
      action: site == null ? const NoAction() : OpenUrl(site, label: 'Open'),
      score: meantScore,
      remembered: false,
      exclusive: true,
    );
  }

  /// The row for a quicklink's keyword. Alone, it leads but leaves
  /// other matches for the word in view; with its space, it is all
  /// there is, as a search's keyword is.
  SearchResult _quicklink(WebSearch search, bool spaced) {
    return SearchResult(
      id: 'web:${search.keyword}:open',
      title: 'Open ${search.name}',
      subtitle: Uri.tryParse(search.url)?.host ?? search.url,
      kind: ResultKind.web,
      action: OpenUrl(search.url, label: 'Open'),
      score: meantScore,
      remembered: false,
      exclusive: spaced,
    );
  }

  SearchResult _searchResult(
    WebSearch search,
    String terms,
    int score, {
    String? completion,
  }) {
    return SearchResult(
      id: 'web:${search.keyword}',
      title: 'Search ${search.name} for “$terms”',
      kind: ResultKind.web,
      action: OpenUrl(search.urlFor(terms), label: 'Search'),
      score: score,
      remembered: false,
      completion: completion,
    );
  }

  static final _withScheme = RegExp(r'^https?://\S+$', caseSensitive: false);
  static final _bare = RegExp(
    r'^[a-z0-9-]+(\.[a-z0-9-]+)*\.([a-z]{2,})(:\d+)?(/\S*)?$',
    caseSensitive: false,
  );

  /// Endings that look like a domain but name a file.
  static const _fileEndings = {
    'exe', 'lnk', 'msi', 'bat', 'cmd', 'dll', 'txt', 'pdf', 'zip', 'png', //
    'jpg', 'jpeg', 'gif', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'csv',
    'json', 'md', 'log', 'ini', 'mp3', 'mp4',
  };

  static ({String url, String shown, bool certain})? _address(String text) {
    if (_withScheme.hasMatch(text)) {
      final shown = text.replaceFirst(
        RegExp(r'^https?://', caseSensitive: false),
        '',
      );
      return (url: text, shown: shown, certain: true);
    }
    final match = _bare.firstMatch(text);
    if (match == null) return null;
    if (_fileEndings.contains(match.group(2)!.toLowerCase())) return null;
    return (url: 'https://$text', shown: text, certain: false);
  }
}
