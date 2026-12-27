import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:watson/platform/linux/secret_service.dart';
import 'package:watson/platform/macos/keychain.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/platform/windows/credentials.dart';

/// These use the OS's real store, under a name of their own so nothing
/// of Watson's is touched, and forget what they kept when done.
void main() {
  final own = 'WatsonTest$pid';
  final KeyStore store = Platform.isWindows
      ? WindowsKeyStore(prefix: '$own/')
      : Platform.isMacOS
      ? MacKeyStore(service: own)
      : LinuxKeyStore(service: own);
  const names = ['first', 'second'];

  // A Linux with no keyring running (as on CI) has nowhere to keep a
  // secret; that is said once, in its own test, and the rest are skipped.
  Object? skip;
  setUpAll(() async {
    try {
      await store.write('probe', 'x');
      await store.delete('probe');
    } on KeyStoreFailure catch (failure) {
      if (!Platform.isLinux) rethrow;
      skip = 'No keyring here: $failure';
    }
  });

  tearDownAll(() async {
    if (skip != null) return;
    for (final name in names) {
      await store.delete(name);
    }
  });

  void keyTest(String description, Future<void> Function() body) =>
      test(description, () async {
        if (skip != null) {
          markTestSkipped('$skip');
          return;
        }
        await body();
      });

  keyTest('nothing kept under a name reads as nothing', () async {
    expect(await store.read('first'), isNull);
  });

  keyTest('forgetting a name with nothing kept is not an error', () async {
    await store.delete('first');
    expect(await store.read('first'), isNull);
  });

  keyTest('what is kept reads back the same, letters of any kind', () async {
    const key = 'sk-ant-api03-abc_DEF-123 é ü 鍵 🔑';
    await store.write('first', key);
    expect(await store.read('first'), key);
  });

  keyTest('keeping again replaces what was kept', () async {
    await store.write('first', 'old');
    await store.write('first', 'new');
    expect(await store.read('first'), 'new');
  });

  keyTest('each name keeps its own', () async {
    await store.write('first', 'one');
    await store.write('second', 'two');
    expect(await store.read('first'), 'one');
    expect(await store.read('second'), 'two');
  });

  keyTest('forgetting one name leaves the others', () async {
    await store.write('first', 'one');
    await store.write('second', 'two');
    await store.delete('first');
    expect(await store.read('first'), isNull);
    expect(await store.read('second'), 'two');
  });

  test('a Linux with no libsecret or keyring says so, and reads '
      'nothing', () async {
    if (!Platform.isLinux || skip == null) {
      markTestSkipped('Only where Linux has no keyring');
      return;
    }
    expect(skip.toString(), contains('no keyring'));
    expect(await store.read('first'), isNull);
  });

  test('Credential Manager refuses more than it can keep', () async {
    if (!Platform.isWindows) {
      markTestSkipped('Windows only');
      return;
    }
    await expectLater(
      store.write('first', 'x' * 2561),
      throwsA(isA<KeyStoreFailure>()),
    );
    expect(await store.read('first'), isNull);
  });
}
