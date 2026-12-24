import 'dart:convert';
import 'dart:io';

/// A small file a store keeps what it knows in, read and written so
/// that nothing in it is lost to a bad read.
///
/// A file that is there but is not what the store wrote is moved aside
/// to [setAsidePath], for the user to look at or put back, and the
/// store starts afresh. One that cannot be opened, held by another
/// program perhaps only for now, is left where it is and not written
/// over while this runs.
class KeptFile {
  KeptFile(this.file);

  final File file;

  /// Whether [file] is there but could not be read, so that what it
  /// holds is not known and must not be written over.
  bool _unread = false;

  /// Where a file that could not be read goes.
  String get setAsidePath => '${file.path}.unreadable';

  /// Where [read] put what it could not read this time; null when it
  /// put nothing there.
  String? get setAside => _setAside;
  String? _setAside;

  /// Whether [file] is there but could not be read.
  bool get unread => _unread;

  /// When the file now set aside, this run or an earlier one, was last
  /// written; null when there is none. What it names, a picture say,
  /// was written no later than this, and is not to be deleted.
  DateTime? get setAsideWritten {
    try {
      return File(setAsidePath).lastModifiedSync();
    } on FileSystemException {
      return null;
    }
  }

  bool get exists => file.existsSync();

  /// What [parse] makes of the file; null when there is no file or it
  /// could not be read. [parse] returns null, or throws, for text that
  /// is not what the store wrote.
  T? read<T extends Object>(T? Function(String text) parse) {
    if (!file.existsSync()) return null;
    final List<int> bytes;
    try {
      bytes = file.readAsBytesSync();
    } on FileSystemException {
      _unread = file.existsSync();
      return null;
    }
    try {
      final value = parse(utf8.decode(bytes));
      if (value != null) {
        _unread = false;
        return value;
      }
    } on Object {
      // Not what was written: set aside below.
    }
    _unread = !_moveAside();
    return null;
  }

  /// Puts [text] in the file. Not over a file that could not be read:
  /// that goes aside first, and while it will not, nothing is written.
  /// False when nothing was.
  bool write(String text) {
    if (_unread && file.existsSync() && !_moveAside()) return false;
    _unread = false;
    try {
      file.parent.createSync(recursive: true);
      // Written beside the file and renamed, so a crash part-way leaves
      // the old one whole.
      final temp = File('${file.path}.tmp');
      temp.writeAsStringSync(text, flush: true);
      temp.renameSync(file.path);
      return true;
    } on FileSystemException {
      return false;
    }
  }

  /// Deletes what was set aside, this run or an earlier one, for a
  /// store told to forget everything.
  void dropSetAside() {
    try {
      File(setAsidePath).deleteSync();
      _setAside = null;
    } on FileSystemException {
      // Not there, or held: what it names is kept a while longer.
    }
  }

  /// Moves the file to [setAsidePath]. False when it is still there.
  bool _moveAside() {
    try {
      file.renameSync(setAsidePath);
      _setAside = setAsidePath;
      return true;
    } on FileSystemException {
      return !file.existsSync();
    }
  }
}
