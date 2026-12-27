import 'dart:convert';
import 'dart:ffi';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

import '../platform.dart';

/// Keeps secrets in the Mac's Keychain, as generic passwords of the
/// service `Watson` with the name as the account. They are not marked to
/// sync, so iCloud Keychain does not carry them to other Macs.
class MacKeyStore implements KeyStore {
  const MacKeyStore({this.service = 'Watson'});

  /// The Keychain's service for Watson's passwords.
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

const _ok = 0;
const _notFound = -25300;
const _utf8 = 0x08000100;

/// Core Foundation objects made for one call, all released after it.
class _Made {
  final _all = <Pointer<Void>>[];

  Pointer<Void> keep(Pointer<Void> object) {
    if (object != nullptr) _all.add(object);
    return object;
  }

  Pointer<Void> string(String text) => using(
    (arena) => keep(
      _cfStringCreate(nullptr, text.toNativeUtf8(allocator: arena), _utf8),
    ),
  );

  Pointer<Void> data(List<int> bytes) => using((arena) {
    final buffer = arena<Uint8>(bytes.isEmpty ? 1 : bytes.length);
    buffer.asTypedList(bytes.length).setAll(0, bytes);
    final made = keep(_cfDataCreate(nullptr, buffer, bytes.length));
    buffer.asTypedList(bytes.length).fillRange(0, bytes.length, 0);
    return made;
  });

  Pointer<Void> dictionary(Map<Pointer<Void>, Pointer<Void>> entries) =>
      using((arena) {
        final keys = arena<Pointer<Void>>(entries.length);
        final values = arena<Pointer<Void>>(entries.length);
        var i = 0;
        for (final entry in entries.entries) {
          keys[i] = entry.key;
          values[i] = entry.value;
          i++;
        }
        return keep(
          _cfDictionaryCreate(
            nullptr,
            keys,
            values,
            entries.length,
            _keyCallBacks,
            _valueCallBacks,
          ),
        );
      });

  void release() {
    for (final object in _all) {
      _cfRelease(object);
    }
  }
}

T _with<T>(T Function(_Made made) use) {
  final made = _Made();
  try {
    return use(made);
  } finally {
    made.release();
  }
}

Map<Pointer<Void>, Pointer<Void>> _item(
  _Made made,
  String service,
  String name,
) => {
  _constant('kSecClass'): _constant('kSecClassGenericPassword'),
  _constant('kSecAttrService'): made.string(service),
  _constant('kSecAttrAccount'): made.string(name),
};

String? _read(String service, String name) => _with((made) {
  final query = made.dictionary({
    ..._item(made, service, name),
    _constant('kSecReturnData'): _true,
    _constant('kSecMatchLimit'): _constant('kSecMatchLimitOne'),
  });
  return using((arena) {
    final found = arena<Pointer<Void>>();
    if (_secItemCopyMatching(query, found) != _ok) return null;
    final data = made.keep(found.value);
    final length = _cfDataGetLength(data);
    return utf8.decode(
      _cfDataGetBytePtr(data).asTypedList(length),
      allowMalformed: true,
    );
  });
});

void _write(String service, String name, String secret) => _with((made) {
  final item = _item(made, service, name);
  final value = {
    _constant('kSecAttrLabel'): made.string('Watson: $name'),
    _constant('kSecValueData'): made.data(utf8.encode(secret)),
  };
  // Replaced in place, so a failure leaves the old one kept.
  final updated = _secItemUpdate(made.dictionary(item), made.dictionary(value));
  if (updated == _ok) return;
  if (updated != _notFound) {
    throw KeyStoreFailure(
      'The Keychain could not replace the old one (error $updated).',
    );
  }
  final added = _secItemAdd(made.dictionary({...item, ...value}), nullptr);
  if (added != _ok) {
    throw KeyStoreFailure('The Keychain could not keep it (error $added).');
  }
});

void _delete(String service, String name) => _with((made) {
  final removed = _secItemDelete(made.dictionary(_item(made, service, name)));
  if (removed != _ok && removed != _notFound) {
    throw KeyStoreFailure('The Keychain could not forget it (error $removed).');
  }
});

final _security = DynamicLibrary.open(
  '/System/Library/Frameworks/Security.framework/Security',
);
final _coreFoundation = DynamicLibrary.open(
  '/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation',
);

/// One of the Security framework's named constants, such as kSecClass.
Pointer<Void> _constant(String name) =>
    _security.lookup<Pointer<Void>>(name).value;

final _true = _coreFoundation.lookup<Pointer<Void>>('kCFBooleanTrue').value;
final _keyCallBacks = _coreFoundation.lookup<Void>(
  'kCFTypeDictionaryKeyCallBacks',
);
final _valueCallBacks = _coreFoundation.lookup<Void>(
  'kCFTypeDictionaryValueCallBacks',
);

final _secItemCopyMatching = _security
    .lookupFunction<
      Int32 Function(Pointer<Void>, Pointer<Pointer<Void>>),
      int Function(Pointer<Void>, Pointer<Pointer<Void>>)
    >('SecItemCopyMatching');
final _secItemAdd = _security
    .lookupFunction<
      Int32 Function(Pointer<Void>, Pointer<Pointer<Void>>),
      int Function(Pointer<Void>, Pointer<Pointer<Void>>)
    >('SecItemAdd');
final _secItemUpdate = _security
    .lookupFunction<
      Int32 Function(Pointer<Void>, Pointer<Void>),
      int Function(Pointer<Void>, Pointer<Void>)
    >('SecItemUpdate');
final _secItemDelete = _security
    .lookupFunction<Int32 Function(Pointer<Void>), int Function(Pointer<Void>)>(
      'SecItemDelete',
    );

final _cfStringCreate = _coreFoundation
    .lookupFunction<
      Pointer<Void> Function(Pointer<Void>, Pointer<Utf8>, Uint32),
      Pointer<Void> Function(Pointer<Void>, Pointer<Utf8>, int)
    >('CFStringCreateWithCString');
final _cfDataCreate = _coreFoundation
    .lookupFunction<
      Pointer<Void> Function(Pointer<Void>, Pointer<Uint8>, IntPtr),
      Pointer<Void> Function(Pointer<Void>, Pointer<Uint8>, int)
    >('CFDataCreate');
final _cfDataGetLength = _coreFoundation
    .lookupFunction<
      IntPtr Function(Pointer<Void>),
      int Function(Pointer<Void>)
    >('CFDataGetLength');
final _cfDataGetBytePtr = _coreFoundation
    .lookupFunction<
      Pointer<Uint8> Function(Pointer<Void>),
      Pointer<Uint8> Function(Pointer<Void>)
    >('CFDataGetBytePtr');
final _cfDictionaryCreate = _coreFoundation
    .lookupFunction<
      Pointer<Void> Function(
        Pointer<Void>,
        Pointer<Pointer<Void>>,
        Pointer<Pointer<Void>>,
        IntPtr,
        Pointer<Void>,
        Pointer<Void>,
      ),
      Pointer<Void> Function(
        Pointer<Void>,
        Pointer<Pointer<Void>>,
        Pointer<Pointer<Void>>,
        int,
        Pointer<Void>,
        Pointer<Void>,
      )
    >('CFDictionaryCreate');
final _cfRelease = _coreFoundation
    .lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>(
      'CFRelease',
    );
