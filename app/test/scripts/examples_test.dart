import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:watson/scripts/script_command.dart';
import 'package:watson/scripts/script_runner.dart';
import 'package:watson/search/result.dart';

/// The example scripts in the repository print what Watson reads. Each
/// is run where its program is installed, and passed over where not.
void main() {
  const runner = ProcessScriptRunner();
  final folder = Directory('../examples/scripts').absolute;

  Future<List<ScriptItem>?> run(String name, String words) async {
    final script = File('${folder.path}/$name').absolute.path;
    final (:program, :arguments) = invocationFor(script, '');
    try {
      final printed = await runner.run(
        program,
        arguments,
        query: words,
        timeout: const Duration(seconds: 30),
      );
      return parseScriptOutput(printed, folder: folder.path);
    } on ScriptFailure catch (failure) {
      if (failure.message.startsWith('Could not start')) {
        markTestSkipped('$program is not installed: ${failure.message}');
        return null;
      }
      rethrow;
    }
  }

  List<String> titles(List<ScriptItem> items) => [
    for (final item in items) item.title,
  ];

  test('every example is listed on the page that says how to add it', () {
    final page = File('${folder.path}/README.md').readAsStringSync();
    final scripts = [
      for (final file in folder.listSync().whereType<File>())
        if (!file.path.endsWith('README.md')) file.uri.pathSegments.last,
    ];
    expect(scripts, isNotEmpty);
    for (final script in scripts) {
      expect(page, contains('[$script]($script)'), reason: script);
    }
  });

  test('ids lists as many as asked for, each copied on Enter', () async {
    final items = await run('ids.py', '3');
    if (items == null) return;
    expect(items, hasLength(3));
    expect(items.first.title, matches(RegExp(r'^[0-9a-f-]{36}$')));
    expect(items.first.action, isA<CopyText>());
  });

  test('emoji finds one by part of its name', () async {
    final items = await run('emoji.py', 'thumbs');
    if (items == null) return;
    expect(titles(items), ['👍  thumbs up', '👎  thumbs down']);
    expect(items.first.icon, const ScriptEmoji('👍'));
  });

  test('time gives the city asked for', () async {
    final items = await run('time.js', 'tokyo');
    if (items == null) return;
    expect(items.single.title, startsWith('Tokyo: '));
  });

  test('base64 turns words both ways', () async {
    final items = await run('base64.ps1', 'aGVsbG8=');
    if (items == null) return;
    expect(titles(items), ['YUdWc2JHOD0=', 'hello']);
  });

  test('password makes passwords as long as asked for', () async {
    final items = await run('password.sh', '12');
    if (items == null) return;
    expect(items, hasLength(5));
    for (final item in items) {
      expect(item.title, hasLength(12));
    }
  });
}
