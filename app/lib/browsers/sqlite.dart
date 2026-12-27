import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// The rows of a query, each a list of its columns as text or whole
/// numbers, as SQLite gives them.
typedef Rows = List<List<Object?>>;

/// Reads SQLite files with the copy of SQLite the OS comes with:
/// winsqlite3 on Windows, the system's library on a Mac and on Linux.
/// Null when there is none to be had, as on a Linux without it.
class Sqlite {
  Sqlite._(DynamicLibrary library)
    : _open = library.lookupFunction<_OpenC, _OpenDart>('sqlite3_open_v2'),
      _close = library.lookupFunction<_CloseC, _CloseDart>('sqlite3_close_v2'),
      _prepare = library.lookupFunction<_PrepareC, _PrepareDart>(
        'sqlite3_prepare_v2',
      ),
      _step = library.lookupFunction<_StepC, _StepDart>('sqlite3_step'),
      _finalize = library.lookupFunction<_StepC, _StepDart>('sqlite3_finalize'),
      _columnCount = library.lookupFunction<_StepC, _StepDart>(
        'sqlite3_column_count',
      ),
      _columnType = library.lookupFunction<_ColumnIntC, _ColumnIntDart>(
        'sqlite3_column_type',
      ),
      _columnInt = library.lookupFunction<_ColumnInt64C, _ColumnInt64Dart>(
        'sqlite3_column_int64',
      ),
      _columnText = library.lookupFunction<_ColumnTextC, _ColumnTextDart>(
        'sqlite3_column_text',
      );

  static Sqlite? _loaded;
  static bool _tried = false;

  /// The OS's SQLite, loaded once.
  static Sqlite? get system {
    if (_tried) return _loaded;
    _tried = true;
    for (final name in _names) {
      try {
        return _loaded = Sqlite._(DynamicLibrary.open(name));
      } on Object {
        // Try the next name.
      }
    }
    return null;
  }

  static List<String> get _names {
    if (Platform.isWindows) return const ['winsqlite3.dll', 'sqlite3.dll'];
    if (Platform.isMacOS) return const ['/usr/lib/libsqlite3.dylib'];
    return const ['libsqlite3.so.0', 'libsqlite3.so'];
  }

  final _OpenDart _open;
  final _CloseDart _close;
  final _PrepareDart _prepare;
  final _StepDart _step;
  final _StepDart _finalize;
  final _StepDart _columnCount;
  final _ColumnIntDart _columnType;
  final _ColumnInt64Dart _columnInt;
  final _ColumnTextDart _columnText;

  static const _readWrite = 0x2;
  static const _create = 0x4;
  static const _ok = 0;
  static const _row = 100;
  static const _done = 101;
  static const _integer = 1;
  static const _null = 5;

  /// The rows [sql] gives in the database at [path]. Throws
  /// [SqliteException] when the file cannot be read as one.
  ///
  /// The file is opened to write, so a write-ahead log beside it is
  /// taken in; open only a copy that may change. With [create] a
  /// database is made there if there is none.
  Rows query(String path, String sql, {bool create = false}) {
    return using((arena) {
      final handle = arena<Pointer<Void>>();
      final opened = _open(
        path.toNativeUtf8(allocator: arena),
        handle,
        create ? _readWrite | _create : _readWrite,
        nullptr,
      );
      final db = handle.value;
      try {
        if (opened != _ok) throw SqliteException('open', opened);
        final statement = arena<Pointer<Void>>();
        final prepared = _prepare(
          db,
          sql.toNativeUtf8(allocator: arena),
          -1,
          statement,
          nullptr,
        );
        if (prepared != _ok) throw SqliteException('prepare', prepared);
        final stmt = statement.value;
        try {
          final rows = <List<Object?>>[];
          final columns = _columnCount(stmt);
          while (true) {
            final stepped = _step(stmt);
            if (stepped == _done) break;
            if (stepped != _row) throw SqliteException('step', stepped);
            rows.add([
              for (var i = 0; i < columns; i++)
                switch (_columnType(stmt, i)) {
                  _null => null,
                  _integer => _columnInt(stmt, i),
                  _ => _text(stmt, i),
                },
            ]);
          }
          return rows;
        } finally {
          _finalize(stmt);
        }
      } finally {
        // Null when the library could not even make a handle.
        if (db != nullptr) _close(db);
      }
    });
  }

  String _text(Pointer<Void> stmt, int column) {
    final text = _columnText(stmt, column);
    if (text == nullptr) return '';
    try {
      return text.toDartString();
    } on FormatException {
      return '';
    }
  }
}

class SqliteException implements Exception {
  const SqliteException(this.step, this.code);
  final String step;
  final int code;

  @override
  String toString() => 'SQLite $step failed with code $code';
}

typedef _OpenC = Int32 Function(
  Pointer<Utf8> path,
  Pointer<Pointer<Void>> db,
  Int32 flags,
  Pointer<Utf8> vfs,
);
typedef _OpenDart = int Function(
  Pointer<Utf8> path,
  Pointer<Pointer<Void>> db,
  int flags,
  Pointer<Utf8> vfs,
);
typedef _CloseC = Int32 Function(Pointer<Void> db);
typedef _CloseDart = int Function(Pointer<Void> db);
typedef _PrepareC = Int32 Function(
  Pointer<Void> db,
  Pointer<Utf8> sql,
  Int32 length,
  Pointer<Pointer<Void>> statement,
  Pointer<Pointer<Utf8>> tail,
);
typedef _PrepareDart = int Function(
  Pointer<Void> db,
  Pointer<Utf8> sql,
  int length,
  Pointer<Pointer<Void>> statement,
  Pointer<Pointer<Utf8>> tail,
);
typedef _StepC = Int32 Function(Pointer<Void> statement);
typedef _StepDart = int Function(Pointer<Void> statement);
typedef _ColumnIntC = Int32 Function(Pointer<Void> statement, Int32 column);
typedef _ColumnIntDart = int Function(Pointer<Void> statement, int column);
typedef _ColumnInt64C = Int64 Function(Pointer<Void> statement, Int32 column);
typedef _ColumnInt64Dart = int Function(Pointer<Void> statement, int column);
typedef _ColumnTextC = Pointer<Utf8> Function(
  Pointer<Void> statement,
  Int32 column,
);
typedef _ColumnTextDart = Pointer<Utf8> Function(
  Pointer<Void> statement,
  int column,
);
