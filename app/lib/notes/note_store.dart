import 'dart:io';

/// A note: one text file, whose first line is its title.
class Note {
  Note({required this.file, required this.text, required this.modified})
    : title = titleOf(text),
      key = text.toLowerCase();

  /// The file's name within the notes folder, such as `Shopping.md`.
  final String file;
  final String text;
  final DateTime modified;

  final String title;

  /// [text] in lower case, for matching.
  final String key;

  static final _heading = RegExp(r'^#+\s*');
  static final _spaces = RegExp(r'\s+');

  /// The first line with anything on it, without the `#` of a Markdown
  /// heading.
  static String titleOf(String text) {
    for (final line in text.split('\n')) {
      final title = line.trim().replaceFirst(_heading, '');
      if (title.isNotEmpty) return title;
    }
    return 'Untitled';
  }

  /// What follows the title, on one line and short enough for a row.
  /// Worked out once, as a note can be long.
  late final String preview = _preview();

  String _preview() {
    final lines = text.split('\n');
    final first = lines.indexWhere((line) => line.trim().isNotEmpty);
    if (first < 0) return '';
    final rest = lines
        .skip(first + 1)
        .join(' ')
        .trim()
        .replaceAll(_spaces, ' ');
    return _short(rest);
  }

  /// The most a row shows of a line.
  static const _wide = 80;

  static String _short(String line) {
    if (line.length <= _wide) return line;
    var end = _wide - 1;
    // Not between the halves of an emoji.
    if (_isLow(line.codeUnitAt(end))) end--;
    return '${line.substring(0, end)}…';
  }

  static bool _isLow(int unit) => unit >= 0xDC00 && unit <= 0xDFFF;

  /// How much of a long line is shown before the word that matched.
  static const _before = 20;

  /// Where the text after the title's line starts in [key].
  late final int _body = _bodyOf(key);

  static int _bodyOf(String text) {
    var start = 0;
    while (start < text.length) {
      var end = text.indexOf('\n', start);
      if (end < 0) end = text.length;
      if (text.substring(start, end).trim().isNotEmpty) return end;
      start = end + 1;
    }
    return text.length;
  }

  /// The first line after the title with one of [words] (in lower case)
  /// on it, on one line and short enough for a row, from near the word
  /// when the line is long. [preview] when none is there.
  ///
  /// Finds the words with [String.indexOf] and reads only that line, so
  /// a long note costs no more than a scan.
  String lineWith(Iterable<String> words) {
    var at = -1;
    for (final word in words) {
      if (word.isEmpty) continue;
      final found = key.indexOf(word, _body);
      if (found >= 0 && (at < 0 || found < at)) at = found;
    }
    if (at < 0) return preview;
    // Lower case keeps every letter's length in Dart, so [at] is the
    // same place in [text].
    final start = key.lastIndexOf('\n', at) + 1;
    var end = text.indexOf('\n', start);
    if (end < 0) end = text.length;
    var shown = text.substring(start, end);
    final from = at - start;
    // A long line is shown from a little before the word, at a space
    // when one is near, so the row always has the word.
    if (shown.length > _wide && from > _wide ~/ 2) {
      var cut = from - _before;
      for (var i = cut; i >= from - 2 * _before; i--) {
        if (_spaces.hasMatch(shown[i])) {
          cut = i + 1;
          break;
        }
      }
      if (_isLow(shown.codeUnitAt(cut))) cut++;
      shown = '…${shown.substring(cut)}';
    }
    return _short(shown.trim().replaceAll(_spaces, ' '));
  }
}

/// The notes in one folder, as `.md` files anyone can read or edit.
/// With [memory] they last only as long as this object and no file is
/// touched, which is what tests want.
class NoteStore {
  NoteStore({DateTime Function()? now, this.memory = false})
    : _now = now ?? DateTime.now;

  final bool memory;

  /// The most notes read from a folder, and the largest one read.
  static const limit = 2000;
  static const largest = 1024 * 1024;

  final DateTime Function() _now;
  Directory? _folder;
  bool get _onDisk => !memory && _folder != null;
  List<Note> _notes = const [];

  /// Every note, the most recently changed first.
  List<Note> get notes => _notes;

  /// Reads the notes in [folder], which becomes where new ones go.
  Future<void> open(Directory folder) async {
    _folder = folder;
    await reload();
  }

  /// Reads the folder again: its files may be edited by other apps.
  Future<void> reload() async {
    final folder = _folder;
    if (!_onDisk || folder == null) return;
    final found = <Note>[];
    try {
      if (await folder.exists()) {
        await for (final entity in folder.list(followLinks: false)) {
          if (entity is! File) continue;
          final name = _name(entity.path);
          if (!name.toLowerCase().endsWith('.md')) continue;
          try {
            final stat = await entity.stat();
            if (stat.size > largest) continue;
            found.add(
              Note(
                file: name,
                text: _unix(await entity.readAsString()),
                modified: stat.modified,
              ),
            );
          } on FileSystemException {
            // Locked, or not text; the rest still load.
          } on FormatException {
            // The same.
          }
          if (found.length >= limit) break;
        }
      }
    } on FileSystemException {
      // The folder cannot be read; what was found so far is kept.
    }
    // Another folder was opened while this one was being read.
    if (!identical(folder, _folder)) return;
    _notes = _sorted(found);
  }

  /// Where [note]'s file is; null while notes are kept in memory.
  String? pathOf(Note note) {
    final folder = _folder;
    return _onDisk && folder != null ? _path(folder, note.file) : null;
  }

  /// The text of [note] as it is now, which another app may have
  /// changed since it was listed.
  String read(Note note) {
    final folder = _folder;
    if (!_onDisk || folder == null) return note.text;
    try {
      return _unix(File(_path(folder, note.file)).readAsStringSync());
    } on FileSystemException {
      return note.text;
    } on FormatException {
      return note.text;
    }
  }

  /// Notes whose last write did not reach the disk.
  final _unwritten = <String>{};

  /// Whether any note is held only in memory, its folder having
  /// refused it.
  bool get hasUnwritten => _unwritten.isNotEmpty;

  /// Keeps [text] as [note], or as a new note when that is null. A note
  /// with nothing in it is not kept, and an old one is removed. Returns
  /// the note as saved, or null when there is none.
  Note? save(Note? note, String text) {
    if (text.trim().isEmpty) {
      if (note != null) delete(note);
      return null;
    }
    if (note != null && note.text == text && !_unwritten.contains(note.file)) {
      return note;
    }
    final file = note?.file ?? _newName(Note.titleOf(text));
    final folder = _folder;
    if (_onDisk && folder != null) {
      try {
        folder.createSync(recursive: true);
        // Written beside the file and renamed, so a crash part-way
        // leaves the old one whole.
        final temp = File('${_path(folder, file)}.tmp');
        temp.writeAsStringSync(text, flush: true);
        temp.renameSync(_path(folder, file));
        _unwritten.remove(file);
      } on FileSystemException {
        // Kept in memory until the app closes; the next save, which
        // comes whenever the note is left, tries again.
        _unwritten.add(file);
      }
    }
    final saved = Note(file: file, text: text, modified: _now());
    _notes = _sorted([
      saved,
      for (final other in _notes)
        if (other.file != file) other,
    ]);
    return saved;
  }

  void delete(Note note) {
    final folder = _folder;
    if (_onDisk && folder != null) {
      final file = File(_path(folder, note.file));
      try {
        file.deleteSync();
      } on FileSystemException {
        // Gone already is as good; one that would not go stays listed.
        if (file.existsSync()) return;
      }
    }
    _unwritten.remove(note.file);
    _notes = [
      for (final other in _notes)
        if (other.file != note.file) other,
    ];
  }

  static List<Note> _sorted(List<Note> notes) =>
      notes..sort((a, b) => b.modified.compareTo(a.modified));

  static final _unsafe = RegExp(r'[<>:"/\\|?*\x00-\x1f]');
  static final _spaces = RegExp(r'\s+');

  /// A file name from [title] that no note has yet. The name is given
  /// once: a note keeps its file when its title changes, so a link to
  /// it from elsewhere still works.
  String _newName(String title) {
    var base = title.replaceAll(_unsafe, ' ').replaceAll(_spaces, ' ').trim();
    if (base.length > 60) base = base.substring(0, 60).trim();
    while (base.endsWith('.')) {
      base = base.substring(0, base.length - 1).trim();
    }
    if (base.isEmpty) base = 'Note';
    final taken = {for (final note in _notes) note.file.toLowerCase()};
    final folder = _folder;
    bool free(String name) =>
        !taken.contains(name.toLowerCase()) &&
        !(_onDisk && folder != null && File(_path(folder, name)).existsSync());
    if (free('$base.md')) return '$base.md';
    for (var n = 2; ; n++) {
      if (free('$base $n.md')) return '$base $n.md';
    }
  }

  static String _path(Directory folder, String file) =>
      '${folder.path}${Platform.pathSeparator}$file';

  static String _name(String path) =>
      path.substring(path.lastIndexOf(Platform.pathSeparator) + 1);

  /// Line ends as the editor has them, whichever app wrote the file.
  static String _unix(String text) => text.replaceAll('\r\n', '\n');
}
