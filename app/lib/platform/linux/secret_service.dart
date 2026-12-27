import 'dart:ffi';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

import '../platform.dart';

/// Keeps secrets with the Secret Service (GNOME Keyring, or KWallet),
/// through libsecret, in the default collection, under the attributes
/// `service` = `Watson` and `account` = the name.
///
/// With no libsecret, or no keyring running, nothing can be kept: Watson
/// never falls back to keeping a secret in a plain file.
class LinuxKeyStore implements KeyStore {
  const LinuxKeyStore({this.service = 'Watson'});

  /// The `service` attribute of Watson's secrets.
  final String service;

  @override
  Future<String?> read(String name) {
    final service = this.service;
    return Isolate.run(() => _read(service, name));
  }

  @override
  Future<void> write(String name, String secret) {
    final service = this.service;
    return Isolate.run(() => _write(service, name, secret));
  }

  @override
  Future<void> delete(String name) {
    final service = this.service;
    return Isolate.run(() => _delete(service, name));
  }
}

const _noKeyring =
    'This computer has no keyring to keep it safely in (such as GNOME '
    'Keyring or KWallet).';

_Secret _library() {
  final library = _Secret.load();
  if (library == null) throw const KeyStoreFailure(_noKeyring);
  return library;
}

/// The schema and attributes of one call, made in its [arena] so they
/// go when the call ends (each call is in an isolate of its own).
class _Names {
  _Names(this.library, this.arena, String service, String name)
    : schema = library.schema(arena),
      serviceKey = 'service'.toNativeUtf8(allocator: arena),
      service = service.toNativeUtf8(allocator: arena),
      accountKey = 'account'.toNativeUtf8(allocator: arena),
      account = name.toNativeUtf8(allocator: arena);

  final _Secret library;
  final Arena arena;
  final Pointer<Uint8> schema;
  final Pointer<Utf8> serviceKey;
  final Pointer<Utf8> service;
  final Pointer<Utf8> accountKey;
  final Pointer<Utf8> account;

  /// What is kept, unlocking the keyring if it must; throws when that
  /// fails, as when the user dismisses the keyring's prompt.
  String? lookup() {
    final error = arena<Pointer<_GError>>();
    final found = library.lookup(
      schema,
      nullptr,
      error,
      serviceKey,
      service,
      accountKey,
      account,
      nullptr,
    );
    if (error.value != nullptr) {
      if (found != nullptr) library.freePassword(found);
      throw KeyStoreFailure(library.failure(error.value));
    }
    if (found == nullptr) return null;
    try {
      return found.toDartString();
    } finally {
      library.freePassword(found);
    }
  }
}

String? _read(String service, String name) {
  final library = _Secret.load();
  if (library == null) return null;
  return using((arena) {
    try {
      return _Names(library, arena, service, name).lookup();
    } on KeyStoreFailure {
      return null;
    }
  });
}

void _write(String service, String name, String secret) {
  final library = _library();
  using((arena) {
    final names = _Names(library, arena, service, name);
    final error = arena<Pointer<_GError>>();
    final ok = library.store(
      names.schema,
      nullptr,
      'Watson: $name'.toNativeUtf8(allocator: arena),
      secret.toNativeUtf8(allocator: arena),
      nullptr,
      error,
      names.serviceKey,
      names.service,
      names.accountKey,
      names.account,
      nullptr,
    );
    if (ok == 0 || error.value != nullptr) {
      throw KeyStoreFailure(library.failure(error.value));
    }
  });
}

void _delete(String service, String name) {
  final library = _Secret.load();
  if (library == null) return;
  using((arena) {
    final names = _Names(library, arena, service, name);
    // Clearing passes over locked secrets without a word, so the
    // keyring is unlocked by looking first, and what is not there is
    // left alone.
    if (names.lookup() == null) return;
    final error = arena<Pointer<_GError>>();
    final cleared = library.clear(
      names.schema,
      nullptr,
      error,
      names.serviceKey,
      names.service,
      names.accountKey,
      names.account,
      nullptr,
    );
    if (error.value != nullptr) {
      throw KeyStoreFailure(library.failure(error.value));
    }
    if (cleared == 0) {
      throw const KeyStoreFailure('The keyring could not forget it.');
    }
  });
}

/// GError.
final class _GError extends Struct {
  @Uint32()
  external int domain;
  @Int32()
  external int code;
  external Pointer<Utf8> message;
}

typedef _StoreC = Int32 Function(
  Pointer<Uint8>,
  Pointer<Utf8>,
  Pointer<Utf8>,
  Pointer<Utf8>,
  Pointer<Void>,
  Pointer<Pointer<_GError>>,
  VarArgs<
    (Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, Pointer<Void>)
  >,
);
typedef _StoreDart = int Function(
  Pointer<Uint8>,
  Pointer<Utf8>,
  Pointer<Utf8>,
  Pointer<Utf8>,
  Pointer<Void>,
  Pointer<Pointer<_GError>>,
  Pointer<Utf8>,
  Pointer<Utf8>,
  Pointer<Utf8>,
  Pointer<Utf8>,
  Pointer<Void>,
);
typedef _LookupC = Pointer<Utf8> Function(
  Pointer<Uint8>,
  Pointer<Void>,
  Pointer<Pointer<_GError>>,
  VarArgs<
    (Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, Pointer<Void>)
  >,
);
typedef _LookupDart = Pointer<Utf8> Function(
  Pointer<Uint8>,
  Pointer<Void>,
  Pointer<Pointer<_GError>>,
  Pointer<Utf8>,
  Pointer<Utf8>,
  Pointer<Utf8>,
  Pointer<Utf8>,
  Pointer<Void>,
);
typedef _ClearC = Int32 Function(
  Pointer<Uint8>,
  Pointer<Void>,
  Pointer<Pointer<_GError>>,
  VarArgs<
    (Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, Pointer<Void>)
  >,
);
typedef _ClearDart = int Function(
  Pointer<Uint8>,
  Pointer<Void>,
  Pointer<Pointer<_GError>>,
  Pointer<Utf8>,
  Pointer<Utf8>,
  Pointer<Utf8>,
  Pointer<Utf8>,
  Pointer<Void>,
);

/// libsecret's password calls, and GLib's to free what they give.
class _Secret {
  _Secret._(DynamicLibrary secret, DynamicLibrary glib)
    : store = secret.lookupFunction<_StoreC, _StoreDart>(
        'secret_password_store_sync',
      ),
      lookup = secret.lookupFunction<_LookupC, _LookupDart>(
        'secret_password_lookup_sync',
      ),
      clear = secret.lookupFunction<_ClearC, _ClearDart>(
        'secret_password_clear_sync',
      ),
      freePassword = secret
          .lookupFunction<
            Void Function(Pointer<Utf8>),
            void Function(Pointer<Utf8>)
          >('secret_password_free'),
      freeError = glib
          .lookupFunction<
            Void Function(Pointer<_GError>),
            void Function(Pointer<_GError>)
          >('g_error_free');

  static _Secret? load() {
    try {
      return _Secret._(
        DynamicLibrary.open('libsecret-1.so.0'),
        DynamicLibrary.open('libglib-2.0.so.0'),
      );
    } on Object {
      return null;
    }
  }

  final _StoreDart store;
  final _LookupDart lookup;
  final _ClearDart clear;
  final void Function(Pointer<Utf8>) freePassword;
  final void Function(Pointer<_GError>) freeError;

  /// A SecretSchema with the two string attributes, laid out by hand:
  /// the name, the flags, then 32 attributes of a name and a type each,
  /// the first with no name ending the list, then reserved fields.
  Pointer<Uint8> schema(Allocator arena) {
    const pointer = 8;
    const size = pointer * 2 + 32 * pointer * 2 + pointer * 8;
    final schema = arena<Uint8>(size);
    schema.asTypedList(size).fillRange(0, size, 0);
    final words = schema.cast<Pointer<Utf8>>();
    words[0] = 'app.watson.Key'.toNativeUtf8(allocator: arena);
    // Flags (word 1) stay 0: SECRET_SCHEMA_NONE.
    words[2] = 'service'.toNativeUtf8(allocator: arena);
    // Its type (word 3) stays 0: SECRET_SCHEMA_ATTRIBUTE_STRING.
    words[4] = 'account'.toNativeUtf8(allocator: arena);
    return schema;
  }

  /// [error]'s message for the user, freeing it.
  String failure(Pointer<_GError> error) {
    if (error == nullptr) return _noKeyring;
    final message = error.ref.message.toDartString();
    freeError(error);
    // With no keyring running, D-Bus names the service it could not
    // find; the user is better told what is missing.
    if (message.contains('org.freedesktop.secrets')) return _noKeyring;
    return 'The keyring could not do it: $message';
  }
}
