import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// A connection to a database that stays open, as a browser's does,
/// so a test can leave a write part done or a log not yet folded in.
class SqliteWriter {
  SqliteWriter._(this._library, this._db);

  /// Opens [path], making it if need be; null with no SQLite here.
  static SqliteWriter? open(String path) {
    final DynamicLibrary library;
    try {
      library = DynamicLibrary.open(
        Platform.isWindows
            ? 'winsqlite3.dll'
            : Platform.isMacOS
            ? '/usr/lib/libsqlite3.dylib'
            : 'libsqlite3.so.0',
      );
    } on Object {
      return null;
    }
    final open = library
        .lookupFunction<
          Int32 Function(
            Pointer<Utf8>,
            Pointer<Pointer<Void>>,
            Int32,
            Pointer<Utf8>,
          ),
          int Function(
            Pointer<Utf8>,
            Pointer<Pointer<Void>>,
            int,
            Pointer<Utf8>,
          )
        >('sqlite3_open_v2');
    return using((arena) {
      final handle = arena<Pointer<Void>>();
      // To read and write, made if not there.
      final opened = open(
        path.toNativeUtf8(allocator: arena),
        handle,
        6,
        nullptr,
      );
      if (opened != 0) throw StateError('SQLite open failed with $opened');
      return SqliteWriter._(library, handle.value);
    });
  }

  final DynamicLibrary _library;
  final Pointer<Void> _db;

  /// Runs every statement in [sql].
  void run(String sql) {
    final exec = _library
        .lookupFunction<
          Int32 Function(
            Pointer<Void>,
            Pointer<Utf8>,
            Pointer<Void>,
            Pointer<Void>,
            Pointer<Pointer<Utf8>>,
          ),
          int Function(
            Pointer<Void>,
            Pointer<Utf8>,
            Pointer<Void>,
            Pointer<Void>,
            Pointer<Pointer<Utf8>>,
          )
        >('sqlite3_exec');
    using((arena) {
      final ran = exec(
        _db,
        sql.toNativeUtf8(allocator: arena),
        nullptr,
        nullptr,
        nullptr,
      );
      if (ran != 0) throw StateError('SQLite failed with $ran on: $sql');
    });
  }

  void close() {
    _library.lookupFunction<
      Int32 Function(Pointer<Void>),
      int Function(Pointer<Void>)
    >('sqlite3_close_v2')(_db);
  }
}
