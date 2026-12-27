import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'browser_profiles.dart';
import 'sqlite.dart';

/// A bookmarked or visited page.
class BrowserPage {
  const BrowserPage({required this.title, required this.url, this.visited});

  /// The page's title; its address when it has none.
  final String title;
  final String url;

  /// When it was last visited, for history.
  final DateTime? visited;
}

/// The most visits read from one profile's history, the latest first.
const historyLimit = 2000;

/// Addresses a browser can be asked to open from outside: not its own
/// pages, nor bookmarklets.
bool isOpenable(String url) {
  final scheme = Uri.tryParse(url)?.scheme.toLowerCase();
  return scheme == 'http' ||
      scheme == 'https' ||
      scheme == 'ftp' ||
      scheme == 'file';
}

/// The bookmarks in a Chrome-family `Bookmarks` file, in the order its
/// folders show them. Anything not understood is passed over.
List<BrowserPage> chromeBookmarks(String json) {
  final pages = <BrowserPage>[];
  void walk(Object? node) {
    if (node is! Map) return;
    final url = node['url'];
    if (node['type'] == 'url' && url is String) {
      if (!isOpenable(url)) return;
      final name = node['name'];
      pages.add(
        BrowserPage(
          title: name is String && name.trim().isNotEmpty ? name.trim() : url,
          url: url,
        ),
      );
      return;
    }
    final children = node['children'];
    if (children is List) children.forEach(walk);
  }

  final Object? decoded;
  try {
    decoded = jsonDecode(json);
  } on FormatException {
    return const [];
  }
  if (decoded is Map && decoded['roots'] is Map) {
    (decoded['roots'] as Map).values.forEach(walk);
  }
  return pages;
}

/// Chrome counts microseconds from the start of 1601, Firefox from the
/// start of 1970.
const _chromeEpochMicros = 11644473600000000;

DateTime? _chromeTime(Object? micros) => micros is int && micros > 0
    ? DateTime.fromMicrosecondsSinceEpoch(micros - _chromeEpochMicros)
    : null;

DateTime? _firefoxTime(Object? micros) => micros is int && micros > 0
    ? DateTime.fromMicrosecondsSinceEpoch(micros)
    : null;

const _chromeHistory =
    'SELECT url, title, last_visit_time FROM urls WHERE hidden = 0 '
    'ORDER BY last_visit_time DESC LIMIT $historyLimit';
const _firefoxHistory =
    'SELECT url, title, last_visit_date FROM moz_places '
    'WHERE hidden = 0 AND last_visit_date IS NOT NULL '
    'ORDER BY last_visit_date DESC LIMIT $historyLimit';
const _firefoxBookmarks =
    'SELECT p.url, b.title FROM moz_bookmarks b '
    'JOIN moz_places p ON p.id = b.fk WHERE b.type = 1 ORDER BY b.id';

List<BrowserPage> _pages(Rows rows, DateTime? Function(Object?) time) {
  final pages = <BrowserPage>[];
  for (final row in rows) {
    final [url, title, ...rest] = row;
    if (url is! String || !isOpenable(url)) continue;
    pages.add(
      BrowserPage(
        title: title is String && title.trim().isNotEmpty ? title.trim() : url,
        url: url,
        visited: rest.isEmpty ? null : time(rest.first),
      ),
    );
  }
  return pages;
}

/// What one read of a profile's file found.
typedef PagesRead = ({List<BrowserPage> bookmarks, List<BrowserPage> history});

/// Reads [file] of a profile of [family]: bookmarks if [bookmarks],
/// history if [history]. A database is read from a copy, since the
/// browser holds its own open and may have locked it. Null when the
/// file could not be read, as while it is locked, so that what was
/// known is kept; none when there is nothing to read it with. It runs
/// off the UI thread, so it never throws.
PagesRead? readBrowserFile(
  BrowserFamily family,
  String file, {
  required bool bookmarks,
  required bool history,
  Sqlite? sqlite,
}) {
  const none = (bookmarks: <BrowserPage>[], history: <BrowserPage>[]);
  try {
    if (family == BrowserFamily.chrome && p.basename(file) == 'Bookmarks') {
      if (!bookmarks) return none;
      return (
        bookmarks: chromeBookmarks(File(file).readAsStringSync()),
        history: const [],
      );
    }
    final database = sqlite ?? Sqlite.system;
    if (database == null) return none;
    return _fromCopy(file, (copy) {
      if (family == BrowserFamily.chrome) {
        return (
          bookmarks: const [],
          history: history
              ? _pages(database.query(copy, _chromeHistory), _chromeTime)
              : const [],
        );
      }
      return (
        bookmarks: bookmarks
            ? _pages(database.query(copy, _firefoxBookmarks), (_) => null)
            : const [],
        history: history
            ? _pages(database.query(copy, _firefoxHistory), _firefoxTime)
            : const [],
      );
    });
  } on Object {
    return null;
  }
}

/// [read] given a copy of the database at [file], with what SQLite
/// keeps beside it: the write-ahead log, so the latest visits are
/// there too, and the rollback journal, so a change the browser is
/// part way through writing is undone in the copy, not read half done.
T _fromCopy<T>(String file, T Function(String copy) read) {
  final folder = Directory.systemTemp.createTempSync('watson-browser-');
  try {
    final copy = p.join(folder.path, p.basename(file));
    File(file).copySync(copy);
    for (final end in const ['-wal', '-journal']) {
      final beside = File('$file$end');
      if (beside.existsSync()) beside.copySync('$copy$end');
    }
    return read(copy);
  } finally {
    try {
      folder.deleteSync(recursive: true);
    } on FileSystemException {
      // The temporary folder is the OS's to clear.
    }
  }
}

/// When [file] last changed, its write-ahead log included; null when
/// it is not there.
DateTime? lastChanged(String file) {
  final stat = File(file).statSync();
  if (stat.type == FileSystemEntityType.notFound) return null;
  final log = File('$file-wal').statSync();
  if (log.type != FileSystemEntityType.notFound &&
      log.modified.isAfter(stat.modified)) {
    return log.modified;
  }
  return stat.modified;
}
