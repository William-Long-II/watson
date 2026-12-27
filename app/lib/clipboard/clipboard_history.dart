import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../search/result.dart';
import '../search/shorten.dart';
import '../search/source.dart';
import '../state/kept_file.dart';

enum ClipboardKind { text, image, files }

/// Something that was copied: text, a picture, or files.
class ClipboardEntry {
  const ClipboardEntry.text(
    String this.text,
    this.copied, {
    this.pinned = false,
  }) : kind = ClipboardKind.text,
       paths = const [],
       image = null,
       width = 0,
       height = 0;

  const ClipboardEntry.files(this.paths, this.copied, {this.pinned = false})
    : kind = ClipboardKind.files,
      text = null,
      image = null,
      width = 0,
      height = 0;

  const ClipboardEntry.image(
    String this.image,
    this.width,
    this.height,
    this.copied, {
    this.pinned = false,
  }) : kind = ClipboardKind.image,
       text = null,
       paths = const [];

  const ClipboardEntry._({
    required this.kind,
    required this.copied,
    required this.text,
    required this.paths,
    required this.image,
    required this.width,
    required this.height,
    required this.pinned,
  });

  /// This entry, pinned or not as [pinned] says, copied at [copied].
  ClipboardEntry _with({bool? pinned, DateTime? copied}) => ClipboardEntry._(
    kind: kind,
    copied: copied ?? this.copied,
    text: text,
    paths: paths,
    image: image,
    width: width,
    height: height,
    pinned: pinned ?? this.pinned,
  );

  final ClipboardKind kind;
  final DateTime copied;

  /// Kept at the top, however old, until unpinned.
  final bool pinned;

  /// The copied text, for [ClipboardKind.text].
  final String? text;

  /// The copied files and folders, for [ClipboardKind.files].
  final List<String> paths;

  /// The name of the PNG in the history's image folder, for
  /// [ClipboardKind.image], and the picture's size in pixels.
  final String? image;
  final int width;
  final int height;

  /// The same for two copies of the same thing, pinned or not.
  String get key => switch (kind) {
    ClipboardKind.text => 't:$text',
    ClipboardKind.files => 'f:${paths.join('|')}',
    ClipboardKind.image => 'i:$image',
  };

  Map<String, Object> _toJson() => {
    'kind': kind.name,
    'copied': copied.millisecondsSinceEpoch,
    if (pinned) 'pinned': true,
    'text': ?text,
    if (kind == ClipboardKind.files) 'paths': paths,
    if (kind == ClipboardKind.image) ...{
      'image': image!,
      'width': width,
      'height': height,
    },
  };

  static ClipboardEntry? _fromJson(Object? json) {
    if (json is! Map) return null;
    final at = json['copied'];
    if (at is! int) return null;
    final copied = DateTime.fromMillisecondsSinceEpoch(at);
    final pinned = json['pinned'] == true;
    // Files written before there were kinds held only text.
    switch (json['kind'] ?? 'text') {
      case 'text':
        final text = json['text'];
        if (text is! String) return null;
        return ClipboardEntry.text(text, copied, pinned: pinned);
      case 'files':
        final paths = json['paths'];
        if (paths is! List) return null;
        final names = paths.whereType<String>().toList();
        if (names.isEmpty) return null;
        return ClipboardEntry.files(names, copied, pinned: pinned);
      case 'image':
        final image = json['image'];
        final width = json['width'];
        final height = json['height'];
        if (image is! String || width is! int || height is! int) return null;
        // Only ever a bare file name, never a path out of the folder.
        if (!_imageName.hasMatch(image)) return null;
        return ClipboardEntry.image(
          image,
          width,
          height,
          copied,
          pinned: pinned,
        );
    }
    return null;
  }

  static final _imageName = RegExp(r'^[0-9a-f]{16}\.png$');
}

/// The last things the user copied: the pinned first, then the rest,
/// newest first.
///
/// The list is one JSON file and each picture a PNG in [images], all
/// unencrypted like the rest of the data folder. With no [file] the
/// list lasts only as long as this object, and with no [images] folder
/// pictures are not kept at all.
class ClipboardHistory {
  ClipboardHistory({File? file, this.images, DateTime Function()? now})
    : _kept = file == null ? null : KeptFile(file),
      _now = now ?? DateTime.now {
    _load();
  }

  /// A list that cannot be read is set aside, and pinned entries in it
  /// keep their pictures.
  final KeptFile? _kept;

  /// Where a list that could not be read was put this run, for the
  /// user to look at or put back; null when there was none.
  String? get setAside => _kept?.setAside;

  /// How many entries are kept besides the pinned; the oldest go first.
  static const limit = 100;

  /// How long an entry is kept unless pinned. What was copied may be
  /// private, and is not left on disk for good unless asked.
  static const keptFor = Duration(days: 30);

  /// How many of the unpinned may be pictures, which are far larger.
  static const imageLimit = 20;

  /// Longer text is not kept: it is a document, not something to paste
  /// again, and would swell the file.
  static const longest = 20000;

  final Directory? images;
  final DateTime Function() _now;
  final _entries = <ClipboardEntry>[];

  List<ClipboardEntry> get entries => List.unmodifiable(_entries);

  DateTime get now => _now();

  /// Where the PNG of an image [entry] is.
  String imagePath(ClipboardEntry entry) =>
      '${images!.path}${Platform.pathSeparator}${entry.image}';

  void addText(String text) {
    if (text.trim().isEmpty || text.length > longest) return;
    _add(ClipboardEntry.text(text, _now()));
  }

  void addFiles(List<String> paths) {
    if (paths.isEmpty) return;
    _add(ClipboardEntry.files(List.unmodifiable(paths), _now()));
  }

  /// Keeps [png], a picture [width] by [height] pixels.
  void addImage(Uint8List png, int width, int height) {
    final images = this.images;
    if (images == null || png.isEmpty) return;
    // Named for its content, so the same picture copied twice is one
    // file and one entry.
    final entry = ClipboardEntry.image(
      '${_fingerprint(png)}.png',
      width,
      height,
      _now(),
    );
    try {
      images.createSync(recursive: true);
      final target = File(imagePath(entry));
      if (!target.existsSync()) target.writeAsBytesSync(png, flush: true);
    } on FileSystemException {
      return;
    }
    _add(entry);
  }

  /// Takes [entry] out, and its picture if it has one.
  void remove(ClipboardEntry entry) {
    if (!_entries.remove(entry)) return;
    _save();
    if (entry.kind == ClipboardKind.image) _deleteUnusedImages();
  }

  /// Pins [entry] to the top, or unpins it back among the rest by when
  /// it was copied. Returns it as it now is, or null if it is not here.
  ClipboardEntry? togglePin(ClipboardEntry entry) {
    if (!_entries.contains(entry)) return null;
    final changed = entry._with(pinned: !entry.pinned);
    final toggled = _toggled(entry, changed);
    _entries
      ..clear()
      ..addAll(toggled);
    // Unpinned, it counts against the limits again.
    _trim();
    _save();
    _deleteUnusedImages();
    return changed;
  }

  /// Whether unpinning [entry] would drop it at once: copied too long
  /// ago, or past a limit once back among the rest by when it was
  /// copied.
  bool unpinDrops(ClipboardEntry entry) {
    if (!entry.pinned || !_entries.contains(entry)) return false;
    final changed = entry._with(pinned: false);
    return _toggled(entry, changed).where(_over()).contains(changed);
  }

  /// The entries with [entry] swapped for [changed]: first if pinned,
  /// else among the unpinned by when it was copied.
  List<ClipboardEntry> _toggled(ClipboardEntry entry, ClipboardEntry changed) {
    final list = [..._entries]..remove(entry);
    final at = changed.pinned
        ? 0
        : list.indexWhere(
            (other) => !other.pinned && other.copied.isBefore(entry.copied),
          );
    return list..insert(at < 0 ? list.length : at, changed);
  }

  /// Empties the history, or all but the pinned with [keepPinned].
  void clear({bool keepPinned = false}) {
    _entries.removeWhere((entry) => !keepPinned || !entry.pinned);
    // Saved first: a list not read when the history opened is set
    // aside by the save, and forgetting everything forgets it too.
    _save();
    if (!keepPinned) _kept?.dropSetAside();
    _deleteUnusedImages();
  }

  /// Puts [entry] at the front of the unpinned, in place of any earlier
  /// copy of it. A pinned copy stays where it is, copied again.
  void _add(ClipboardEntry entry) {
    final pinnedAt = _entries.indexWhere(
      (other) => other.pinned && other.key == entry.key,
    );
    if (pinnedAt >= 0) {
      _entries[pinnedAt] = _entries[pinnedAt]._with(copied: entry.copied);
    }
    if (pinnedAt < 0) {
      _entries.removeWhere((other) => !other.pinned && other.key == entry.key);
      _entries.insert(_entries.where((other) => other.pinned).length, entry);
    }
    _trim();
    _save();
    _deleteUnusedImages();
  }

  /// Drops, of the unpinned, what is too old, the oldest pictures past
  /// [imageLimit] and the oldest entries past [limit].
  void _trim() => _entries.removeWhere(_over());

  /// Whether each entry, asked in order from the first, is one [_trim]
  /// drops.
  bool Function(ClipboardEntry) _over() {
    final now = _now();
    var pictures = 0;
    var kept = 0;
    return (entry) =>
        !entry.pinned &&
        (now.difference(entry.copied) > keptFor ||
            (entry.kind == ClipboardKind.image && ++pictures > imageLimit) ||
            ++kept > limit);
  }

  void _deleteUnusedImages() {
    final images = this.images;
    if (images == null || !images.existsSync()) return;
    // A list not read may want any of them.
    if (_kept?.unread ?? false) return;
    // One set aside wants only those there when it was last written.
    final asideWritten = _kept?.setAsideWritten;
    final wanted = {for (final entry in _entries) ?entry.image};
    try {
      for (final found in images.listSync()) {
        if (found is! File || !found.path.endsWith('.png')) continue;
        final name = found.uri.pathSegments.last;
        if (wanted.contains(name)) continue;
        if (asideWritten != null &&
            !found.lastModifiedSync().isAfter(asideWritten)) {
          continue;
        }
        found.deleteSync();
      }
    } on FileSystemException {
      // Left behind until the next clean-up.
    }
  }

  /// FNV-1a over [bytes], as sixteen hex digits.
  static String _fingerprint(Uint8List bytes) {
    var hash = 0xcbf29ce484222325;
    for (final byte in bytes) {
      hash = (hash ^ byte) * 0x100000001b3;
    }
    String half(int value) => value.toRadixString(16).padLeft(8, '0');
    return half(hash >>> 32) + half(hash & 0xffffffff);
  }

  void _load() {
    final read = _kept?.read((text) {
      final json = jsonDecode(text);
      if (json is! Map || json['entries'] is! List) return null;
      return [
        for (final item in json['entries'] as List)
          ?ClipboardEntry._fromJson(item),
      ];
    });
    if (read == null) return;
    var aged = false;
    for (final entry in read) {
      // A picture whose file has gone cannot be shown or pasted.
      if (entry.kind == ClipboardKind.image &&
          (images == null || !File(imagePath(entry)).existsSync())) {
        continue;
      }
      if (!entry.pinned && _now().difference(entry.copied) > keptFor) {
        aged = true;
        continue;
      }
      _entries.add(entry);
    }
    // Pinned first, whatever order the file was in.
    final pinned = _entries.where((entry) => entry.pinned).toList();
    _entries
      ..removeWhere((entry) => entry.pinned)
      ..insertAll(0, pinned);
    if (aged) {
      _save();
      _deleteUnusedImages();
    }
  }

  /// Not saved, the list is still held until the app closes.
  void _save() {
    _kept?.write(
      jsonEncode({
        'entries': [for (final entry in _entries) entry._toJson()],
      }),
    );
  }
}

/// Entries marked in the list to be pasted together, in the order they
/// were marked. Held only while the bar is open.
class ClipboardMarks {
  final _keys = <String>[];

  bool get isEmpty => _keys.isEmpty;

  void toggle(ClipboardEntry entry) {
    if (!_keys.remove(entry.key)) _keys.add(entry.key);
  }

  void unmark(ClipboardEntry entry) => _keys.remove(entry.key);

  void clear() => _keys.clear();

  /// The marked among [entries], in the order they were marked.
  List<ClipboardEntry> of(Iterable<ClipboardEntry> entries) {
    final byKey = {for (final entry in entries) entry.key: entry};
    return [for (final key in _keys) ?byKey[key]];
  }
}

/// Lists the clipboard history when the query starts with [keyword]:
/// `cb` for all of it, `cb words` for entries containing the words.
class ClipboardSource implements SearchSource {
  ClipboardSource(
    this._history, {
    ClipboardMarks? marks,
    this.images = true,
    this.files = true,
    this.keyword = 'cb',
  }) : _marks = marks ?? ClipboardMarks();

  final String keyword;

  /// Above apps, as the keyword leaves no doubt what is wanted. Each
  /// older entry scores one less, which keeps them in order.
  static const score = 12000;

  final ClipboardHistory _history;
  final ClipboardMarks _marks;

  /// Whether pictures and files already in the history are listed.
  final bool images;
  final bool files;

  @override
  Future<void> refresh() async {}

  @override
  List<SearchResult> search(String query) {
    final typed = query.trim();
    final lower = typed.toLowerCase();
    if (lower != keyword && !lower.startsWith('$keyword ')) return const [];
    final wanted = lower.substring(keyword.length).trim();

    final now = _history.now;
    final entries = _history.entries;
    final marked = _marks.of(
      entries.where((entry) => files || entry.kind != ClipboardKind.files),
    );
    // With any marked, Enter on any row pastes them all.
    final together = marked.isEmpty
        ? null
        : PasteText(
            [for (final e in marked) e.text ?? e.paths.join('\n')].join('\n'),
            label: 'Paste ${marked.length} marked',
          );
    final results = <SearchResult>[];
    for (final (index, entry) in entries.indexed) {
      final at = marked.indexOf(entry);
      final number = at < 0 ? null : at + 1;
      final String title;
      final String searched;
      final String? detail;
      final ResultAction action;
      final List<ResultAction> more;
      String? picture;
      switch (entry.kind) {
        case ClipboardKind.text:
          final text = entry.text!;
          title = _oneLine(text);
          searched = text;
          final lines = '\n'.allMatches(text.trim()).length + 1;
          detail = lines > 1 ? '$lines lines' : null;
          action = PasteText(text);
          more = [
            CopyText(text),
            MarkCopy(entry, marked: number != null),
            PinCopy(entry, drops: _history.unpinDrops(entry)),
            ForgetCopy(entry),
          ];
        case ClipboardKind.files:
          if (!files) continue;
          final names = [for (final path in entry.paths) _name(path)];
          title = names.length == 1
              ? names.first
              : '${names.first} and ${names.length - 1} more';
          searched = entry.paths.join('\n');
          detail = _folder(entry.paths.first);
          action = PasteFiles(entry.paths);
          more = [
            PasteText(entry.paths.join('\n'), label: 'Paste as plain text'),
            CopyFiles(entry.paths, label: 'Copy'),
            MarkCopy(entry, marked: number != null),
            PinCopy(entry, drops: _history.unpinDrops(entry)),
            ForgetCopy(entry),
          ];
        case ClipboardKind.image:
          if (!images) continue;
          title = 'Image';
          searched = 'image picture screenshot';
          detail = '${entry.width} × ${entry.height}';
          picture = _history.imagePath(entry);
          action = PasteImage(picture);
          more = [
            CopyImage(picture),
            PinCopy(entry, drops: _history.unpinDrops(entry)),
            ForgetCopy(entry),
          ];
      }

      var highlights = const <int>[];
      if (wanted.isNotEmpty) {
        if (!searched.toLowerCase().contains(wanted)) continue;
        final at = title.toLowerCase().indexOf(wanted);
        if (at >= 0) {
          highlights = [for (var i = 0; i < wanted.length; i++) at + i];
        }
      }
      results.add(
        SearchResult(
          // The position, not the content, so nothing copied reaches logs.
          id: 'clipboard:$index',
          title: title,
          subtitle: [
            if (number != null) 'Marked $number',
            if (entry.pinned) 'Pinned',
            _ago(now.difference(entry.copied)),
            ?detail,
          ].join(' · '),
          kind: ResultKind.clipboard,
          action: together ?? action,
          score: score - index,
          highlights: highlights,
          picturePath: picture,
          remembered: false,
          exclusive: true,
          // Its own paste stays at hand, as Ctrl+Enter.
          more: together == null ? more : [action, ...more],
        ),
      );
    }
    if (results.isEmpty) {
      // Say so, or the keyword looks as if it did nothing.
      results.add(
        SearchResult(
          id: 'clipboard:none',
          title: wanted.isEmpty
              ? 'Nothing copied yet'
              : 'Nothing copied contains “$wanted”',
          subtitle: wanted.isEmpty
              ? 'What you copy from now on is listed here'
              : null,
          kind: ResultKind.clipboard,
          action: const NoAction(),
          score: score,
          remembered: false,
          exclusive: true,
        ),
      );
    }
    return results;
  }

  static final _whitespace = RegExp(r'\s+');
  static final _separator = RegExp(r'[\\/]');
  static final _trailing = RegExp(r'[\\/]+$');

  /// [text] on one line and short enough for a row.
  static String _oneLine(String text) {
    final line = text.trim().replaceAll(_whitespace, ' ');
    return shorten(line, 120);
  }

  static String _name(String path) {
    final trimmed = path.replaceFirst(_trailing, '');
    final at = trimmed.lastIndexOf(_separator);
    return at < 0 ? trimmed : trimmed.substring(at + 1);
  }

  static String? _folder(String path) {
    final trimmed = path.replaceFirst(_trailing, '');
    final at = trimmed.lastIndexOf(_separator);
    return at <= 0 ? null : trimmed.substring(0, at);
  }

  static String _ago(Duration age) {
    if (age.inMinutes < 1) return 'just now';
    if (age.inHours < 1) return '${age.inMinutes} min ago';
    if (age.inDays < 1) return '${age.inHours} h ago';
    return age.inDays == 1 ? 'yesterday' : '${age.inDays} days ago';
  }
}
