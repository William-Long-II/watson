import 'dart:convert';
import 'dart:ffi';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

import '../platform.dart';

/// Keeps secrets in Windows' Credential Manager, as generic credentials
/// named `Watson/<name>`. They are kept for this computer only, so they
/// do not travel with a roaming profile.
class WindowsKeyStore implements KeyStore {
  const WindowsKeyStore({this.prefix = 'Watson/'});

  /// Put before each name, so Watson's credentials are known as its own.
  final String prefix;

  @override
  Future<String?> read(String name) {
    final target = '$prefix$name';
    return Isolate.run(() => _read(target));
  }

  @override
  Future<void> write(String name, String secret) {
    final target = '$prefix$name';
    return Isolate.run(() => _write(target, secret));
  }

  @override
  Future<void> delete(String name) {
    final target = '$prefix$name';
    return Isolate.run(() => _delete(target));
  }
}

const _generic = 1;
const _localMachine = 2;

/// Credential Manager takes no more than this in a credential.
const _most = 5 * 512;

String? _read(String target) => using((arena) {
  final found = arena<Pointer<_Credential>>();
  if (_credRead(target.toNativeUtf16(allocator: arena), _generic, 0, found) ==
      0) {
    return null;
  }
  try {
    final credential = found.value.ref;
    final bytes = credential.blob.asTypedList(credential.blobSize);
    return utf8.decode(bytes, allowMalformed: true);
  } finally {
    _credFree(found.value.cast());
  }
});

void _write(String target, String secret) => using((arena) {
  final bytes = utf8.encode(secret);
  if (bytes.length > _most) {
    throw const KeyStoreFailure('That is too long to keep safely.');
  }
  final blob = arena<Uint8>(bytes.isEmpty ? 1 : bytes.length);
  blob.asTypedList(bytes.length).setAll(0, bytes);
  final credential = arena<_Credential>();
  credential.ref
    ..type = _generic
    ..targetName = target.toNativeUtf16(allocator: arena)
    ..blobSize = bytes.length
    ..blob = blob
    ..persist = _localMachine
    ..userName = 'Watson'.toNativeUtf16(allocator: arena);
  final ok = _credWrite(credential, 0);
  // The copy made for Credential Manager is not left lying in memory.
  blob.asTypedList(bytes.length).fillRange(0, bytes.length, 0);
  if (ok == 0) {
    throw const KeyStoreFailure('Credential Manager could not keep it.');
  }
});

void _delete(String target) => using((arena) {
  if (_credDelete(target.toNativeUtf16(allocator: arena), _generic, 0) != 0) {
    return;
  }
  // Dart cannot be sure of GetLastError, so whether it failed only
  // because nothing was kept is asked of Credential Manager again.
  if (_read(target) == null) return;
  throw const KeyStoreFailure('Credential Manager could not forget it.');
});

/// CREDENTIALW.
final class _Credential extends Struct {
  @Uint32()
  external int flags;
  @Uint32()
  external int type;
  external Pointer<Utf16> targetName;
  external Pointer<Utf16> comment;
  @Uint32()
  external int lastWrittenLow;
  @Uint32()
  external int lastWrittenHigh;
  @Uint32()
  external int blobSize;
  external Pointer<Uint8> blob;
  @Uint32()
  external int persist;
  @Uint32()
  external int attributeCount;
  external Pointer<Void> attributes;
  external Pointer<Utf16> targetAlias;
  external Pointer<Utf16> userName;
}

final _advapi32 = DynamicLibrary.open('advapi32.dll');

final _credRead = _advapi32
    .lookupFunction<
      Int32 Function(
        Pointer<Utf16>,
        Uint32,
        Uint32,
        Pointer<Pointer<_Credential>>,
      ),
      int Function(Pointer<Utf16>, int, int, Pointer<Pointer<_Credential>>)
    >('CredReadW');
final _credWrite = _advapi32
    .lookupFunction<
      Int32 Function(Pointer<_Credential>, Uint32),
      int Function(Pointer<_Credential>, int)
    >('CredWriteW');
final _credDelete = _advapi32
    .lookupFunction<
      Int32 Function(Pointer<Utf16>, Uint32, Uint32),
      int Function(Pointer<Utf16>, int, int)
    >('CredDeleteW');
final _credFree = _advapi32
    .lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>(
      'CredFree',
    );
