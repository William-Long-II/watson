import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:watson/platform/macos/mac_signature.dart';
import 'package:watson/platform/macos/mac_update.dart';
import 'package:watson/platform/platform.dart';

void main() {
  test('the bundle is the app the program is inside', () {
    expect(
      macBundleOf('/Applications/watson.app/Contents/MacOS/watson'),
      '/Applications/watson.app',
    );
    expect(
      macBundleOf('/Users/a/My Apps/Watson 2.app/Contents/MacOS/watson'),
      '/Users/a/My Apps/Watson 2.app',
    );
    expect(macBundleOf('/usr/local/bin/watson'), isNull);
  });

  Future<String> failure(String executable) async {
    try {
      await MacUpdateInstaller(
        executable: executable,
        appPid: 1,
      ).install('/tmp/none.zip');
    } on UpdateFailure catch (failure) {
      return failure.message;
    }
    return '';
  }

  test('says so when Watson is not running from an app', () async {
    expect(await failure('/usr/local/bin/watson'), contains('nothing to'));
  });

  test('asks to be moved when macOS runs it from a copy', () async {
    expect(
      await failure(
        '/private/var/folders/x/T/AppTranslocation/1F/d/watson.app'
        '/Contents/MacOS/watson',
      ),
      contains('Move Watson into Applications'),
    );
  });

  test('the team is read from what codesign prints', () {
    expect(
      macTeamIn(
        'Executable=/Applications/watson.app/Contents/MacOS/watson\n'
        'Authority=Developer ID Application: Someone (AB12CD34EF)\n'
        'TeamIdentifier=AB12CD34EF\n'
        'Runtime Version=15.0.0\n',
      ),
      'AB12CD34EF',
    );
    // Signed by nobody in particular, as a build made by hand is.
    expect(macTeamIn('Signature=adhoc\nTeamIdentifier=not set\n'), isNull);
    expect(macTeamIn(''), isNull);
  });

  group('on a Mac', skip: !Platform.isMacOS, () {
    late Directory folder;
    late String bundle;

    /// An app that only says which version it is.
    void makeApp(String at, String version) {
      Directory('$at/Contents/MacOS').createSync(recursive: true);
      File('$at/Contents/version').writeAsStringSync(version);
    }

    String installed() => File('$bundle/Contents/version').readAsStringSync();

    Future<String> zipOf(String version) async {
      final made = Directory('${folder.path}/made')..createSync();
      makeApp('${made.path}/watson.app', version);
      final zip = '${folder.path}/new.zip';
      final zipped = await Process.run('/usr/bin/ditto', [
        '-c',
        '-k',
        '--keepParent',
        '${made.path}/watson.app',
        zip,
      ]);
      expect(zipped.exitCode, 0);
      made.deleteSync(recursive: true);
      return zip;
    }

    Future<void> until(bool Function() done) async {
      for (var i = 0; i < 150 && !done(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }

    setUp(() {
      folder = Directory.systemTemp.createTempSync('watson-update');
      // Named as a user might rename it; the name is kept.
      bundle = '${folder.path}/Apps/My Watson.app';
      makeApp(bundle, 'old');
    });

    tearDown(() => folder.deleteSync(recursive: true));

    test('an app signed by another team is not put in', () async {
      final zip = await zipOf('new');
      final asked = <String>[];

      await expectLater(
        MacUpdateInstaller(
          executable: '$bundle/Contents/MacOS/watson',
          appPid: pid,
          reopen: false,
          teamOf: (app) async {
            asked.add(app);
            return app == bundle ? 'AB12CD34EF' : 'ZZ99ZZ99ZZ';
          },
        ).install(zip),
        throwsA(
          isA<UpdateFailure>().having(
            (f) => f.message,
            'message',
            contains('not signed by the makers'),
          ),
        ),
      );

      expect(asked, hasLength(2));
      expect(installed(), 'old');
      expect(Directory('${folder.path}/Apps').listSync(), hasLength(1));
    });

    test('codesign finds no team in an app made by hand', () async {
      expect(await macTeamOf(bundle), isNull);
    });

    test('replaces the app once Watson has closed', () async {
      final zip = await zipOf('new');
      final running = await Process.start('/bin/sleep', ['2']);

      await MacUpdateInstaller(
        executable: '$bundle/Contents/MacOS/watson',
        appPid: running.pid,
        reopen: false,
      ).install(zip);

      // Not while it runs.
      await Future<void>.delayed(const Duration(milliseconds: 700));
      expect(installed(), 'old');

      final beside = Directory('${folder.path}/Apps');
      bool done() =>
          File('$bundle/Contents/version').existsSync() &&
          installed() == 'new' &&
          beside.listSync().length == 1;
      await until(done);
      expect(installed(), 'new');
      expect(
        [for (final entry in beside.listSync()) entry.path],
        [bundle],
        reason: 'nothing is left beside the app',
      );
    });

    test('leaves the app alone when the download is not an app', () async {
      final zip = File('${folder.path}/bad.zip')..writeAsStringSync('no');

      await expectLater(
        MacUpdateInstaller(
          executable: '$bundle/Contents/MacOS/watson',
          appPid: 1,
          reopen: false,
        ).install(zip.path),
        throwsA(isA<UpdateFailure>()),
      );

      expect(installed(), 'old');
      expect(Directory('${folder.path}/Apps').listSync().length, 1);
    });
  });
}
