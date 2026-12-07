import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/update/release.dart';
import 'package:watson/update/update_feed.dart';

/// The feed against a server on this computer, so the fetching and the
/// checking are the real ones.
void main() {
  late HttpServer server;
  late Directory folder;
  late HttpUpdateFeed feed;
  final installer = List<int>.generate(200000, (i) => i % 251);
  final agents = <String?>[];

  String at(String path) => 'http://127.0.0.1:${server.port}$path';

  setUp(() async {
    agents.clear();
    folder = Directory.systemTemp.createTempSync('watson-update');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      agents.add(request.headers.value(HttpHeaders.userAgentHeader));
      switch (request.uri.path) {
        case '/watson-update.json':
          request.response.write('{"version": "9.1.0"}');
        case '/Watson-9.1.0-setup.exe':
          request.response.contentLength = installer.length;
          request.response.add(installer);
        case '/moved':
          await request.response.redirect(
            Uri.parse(at('/Watson-9.1.0-setup.exe')),
          );
          return;
        case '/broken':
          request.response.statusCode = HttpStatus.internalServerError;
        default:
          request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });
    feed = HttpUpdateFeed(
      version: '2.0.0',
      folder: Directory('${folder.path}${Platform.pathSeparator}updates'),
      manifestUrl: at('/watson-update.json'),
    );
  });

  tearDown(() async {
    await server.close(force: true);
    folder.deleteSync(recursive: true);
  });

  Release release(String path, {List<int>? hashOf}) => Release(
    version: const Version(9, 1, 0),
    url: at(path),
    sha256: sha256.convert(hashOf ?? installer).toString(),
  );

  Matcher fails(String message) => throwsA(
    isA<UpdateFailure>().having((f) => f.message, 'message', message),
  );

  test('reads the manifest, and says which Watson is asking', () async {
    expect(await feed.manifest(), '{"version": "9.1.0"}');
    expect(agents.single, 'Watson/2.0.0');
  });

  test('says when nothing has been published', () async {
    final none = HttpUpdateFeed(
      version: '2.0.0',
      folder: folder,
      manifestUrl: at('/nothing'),
    );
    expect(none.manifest, fails('No release has been published yet.'));
  });

  test('says what the server answered when it is not well', () async {
    final broken = HttpUpdateFeed(
      version: '2.0.0',
      folder: folder,
      manifestUrl: at('/broken'),
    );
    expect(broken.manifest, fails('The server answered 500.'));
  });

  test('says when the server cannot be reached', () async {
    final port = server.port;
    await server.close(force: true);
    final gone = HttpUpdateFeed(
      version: '2.0.0',
      folder: folder,
      manifestUrl: 'http://127.0.0.1:$port/watson-update.json',
    );
    expect(gone.manifest, fails('Could not reach the server.'));
  });

  test('fetches the installer, following where it has moved to', () async {
    final progress = <double>[];
    final path = await feed.download(
      release('/moved'),
      onProgress: progress.add,
    );

    expect(path, endsWith('moved'));
    expect(File(path).readAsBytesSync(), installer);
    expect(progress.last, 1.0);
    expect(progress, everyElement(inInclusiveRange(0, 1)));
  });

  test('keeps the name the installer was published under', () async {
    final path = await feed.download(release('/Watson-9.1.0-setup.exe'));
    expect(path, endsWith('Watson-9.1.0-setup.exe'));
  });

  test('refuses and removes a file that is not the one published', () async {
    final wrong = release('/Watson-9.1.0-setup.exe', hashOf: [1, 2, 3]);

    await expectLater(
      feed.download(wrong),
      fails('The download is not the file that was published.'),
    );
    final kept = Directory('${folder.path}${Platform.pathSeparator}updates');
    expect(kept.listSync(), isEmpty);
  });

  test('the installers of updates gone by are removed', () async {
    final kept = Directory('${folder.path}${Platform.pathSeparator}updates')
      ..createSync(recursive: true);
    File('${kept.path}${Platform.pathSeparator}Watson-9.0.0-setup.exe')
        .writeAsStringSync('the one before');

    final path = await feed.download(release('/Watson-9.1.0-setup.exe'));

    expect([for (final file in kept.listSync()) file.path], [path]);
  });
}
