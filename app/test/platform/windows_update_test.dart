import 'package:flutter_test/flutter_test.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/platform/windows/windows_platform.dart';

void main() {
  const mine = r'C:\Programs\Watson\watson.exe';
  // Nothing is at this path, so an installer let through cannot start.
  const download = r'C:\nowhere\Watson-9.1.0-setup.exe';

  Future<String> refused(Map<String, String?> signers) async {
    final asked = <String>[];
    try {
      await WindowsUpdateInstaller(
        executable: mine,
        signerOf: (path) async {
          asked.add(path);
          return signers[path];
        },
      ).install(download);
    } on UpdateFailure catch (failure) {
      return '${asked.length}: ${failure.message}';
    }
    return 'started';
  }

  test('an installer signed by someone else is not run', () async {
    expect(
      await refused({mine: 'CN=Us', download: 'CN=Them'}),
      startsWith('2: The download is not signed by the makers'),
    );
  });

  test('nor is one that is not signed at all', () async {
    expect(
      await refused({mine: 'CN=Us', download: null}),
      startsWith('2: The download is not signed by the makers'),
    );
  });

  test('one signed as this copy is goes on to be started', () async {
    expect(
      await refused({mine: 'CN=Us', download: 'CN=Us'}),
      startsWith('2: The installer could not be started'),
    );
  });

  test('a copy made by hand has no one to match, and asks no more', () async {
    expect(
      await refused({mine: null, download: null}),
      startsWith('1: The installer could not be started'),
    );
  });

  test('a check that cannot be made stops the update', () async {
    await expectLater(
      WindowsUpdateInstaller(
        executable: mine,
        signerOf: (path) async => throw Exception('no answer'),
      ).install(download),
      throwsA(
        isA<UpdateFailure>().having(
          (f) => f.message,
          'message',
          'The download could not be checked.',
        ),
      ),
    );
  });
}
