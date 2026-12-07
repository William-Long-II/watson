import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../platform/platform.dart';
import 'release.dart';

/// Reads the manifest of the newest release, and fetches installers,
/// over HTTPS.
class HttpUpdateFeed implements UpdateFeed {
  HttpUpdateFeed({
    required this.version,
    required this.folder,
    this.manifestUrl = _manifest,
  });

  /// Where the newest release is described.
  final String manifestUrl;

  /// This build's version, to say who is asking.
  final String version;

  /// Where a downloaded installer is kept until it is run.
  final Directory folder;

  static const _manifest =
      'https://github.com/William-Long-II/watson/releases/latest/download/'
      'watson-update.json';

  /// No installer is near this size; more is not one.
  static const _most = 300 * 1024 * 1024;

  static const _patience = Duration(seconds: 20);

  Future<HttpClientResponse> _get(HttpClient client, String url) async {
    final request = await client.getUrl(Uri.parse(url)).timeout(_patience);
    request.headers.set(HttpHeaders.userAgentHeader, 'Watson/$version');
    final response = await request.close().timeout(_patience);
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<void>();
      throw UpdateFailure(
        response.statusCode == HttpStatus.notFound
            ? 'No release has been published yet.'
            : 'The server answered ${response.statusCode}.',
      );
    }
    return response;
  }

  Future<T> _reach<T>(Future<T> Function(HttpClient client) ask) async {
    final client = HttpClient()..connectionTimeout = _patience;
    try {
      return await ask(client);
    } on SocketException {
      throw const UpdateFailure('Could not reach the server.');
    } on HandshakeException {
      throw const UpdateFailure('Could not reach the server securely.');
    } on HttpException {
      throw const UpdateFailure('The download was cut short.');
    } on TimeoutException {
      throw const UpdateFailure('The server took too long to answer.');
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<String> manifest() => _reach((client) async {
    final response = await _get(client, manifestUrl);
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(_patience)) {
      bytes.add(chunk);
      if (bytes.length > 64 * 1024) {
        throw const UpdateFailure('The release is not described as expected.');
      }
    }
    return String.fromCharCodes(bytes.takeBytes());
  });

  /// Removes the installers of updates gone by, which were run long
  /// ago. One still held by another program is left for next time.
  void _clearOut() {
    try {
      for (final old in folder.listSync()) {
        try {
          if (old is File) old.deleteSync();
        } on FileSystemException {
          continue;
        }
      }
    } on FileSystemException {
      // Nothing to clear, or not ours to list.
    }
  }

  @override
  Future<String> download(
    Release release, {
    void Function(double done)? onProgress,
  }) => _reach((client) async {
    final response = await _get(client, release.url);
    final name = Uri.parse(release.url).pathSegments.last;
    folder.createSync(recursive: true);
    final file = File('${folder.path}${Platform.pathSeparator}$name');
    _clearOut();
    final total = response.contentLength;
    var read = 0;
    final hash = AccumulatorSink<Digest>();
    final hasher = sha256.startChunkedConversion(hash);
    final sink = file.openWrite();
    try {
      await for (final chunk in response.timeout(_patience)) {
        read += chunk.length;
        if (read > _most) {
          throw const UpdateFailure('The download is too large to be right.');
        }
        hasher.add(chunk);
        sink.add(chunk);
        if (total > 0) onProgress?.call(read / total);
      }
    } finally {
      await sink.close();
    }
    hasher.close();
    if (hash.events.single.toString() != release.sha256) {
      file.deleteSync();
      throw const UpdateFailure(
        'The download is not the file that was published.',
      );
    }
    return file.path;
  });
}

/// Keeps what a chunked conversion gives out.
class AccumulatorSink<T> implements Sink<T> {
  final events = <T>[];

  @override
  void add(T event) => events.add(event);

  @override
  void close() {}
}
