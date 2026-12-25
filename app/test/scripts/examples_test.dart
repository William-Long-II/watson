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
    // The page tells those without Windows PowerShell to give pwsh, so
    // the PowerShell example is run with it where powershell is missing,
    // as on Linux.
    final programs = [program, if (program == 'powershell') 'pwsh'];
    for (final (index, program) in programs.indexed) {
      try {
        final printed = await runner.run(
          program,
          arguments,
          query: words,
          // Watson itself gives a script five seconds; a CI machine can
          // be slow to start a program, so the test allows more.
          timeout: const Duration(seconds: 30),
        );
        return parseScriptOutput(printed, folder: folder.path);
      } on ScriptFailure catch (failure) {
        if (!failure.message.startsWith('Could not start')) rethrow;
        if (index == programs.length - 1) {
          markTestSkipped('${programs.join(' and ')} not installed');
        }
      }
    }
    return null;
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

  test('ids gives the usual five for a sign that is not a number', () async {
    final items = await run('ids.py', '²');
    if (items == null) return;
    expect(items, hasLength(5));
  });

  test('emoji lists every one it has when no words are given', () async {
    final items = await run('emoji.py', '');
    if (items == null) return;
    // Watson shows 50 rows at most, so the last in the list must still
    // be among them.
    expect(titles(items).last, '🔗  link');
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

  test('base64 gives no second row for words that only look like it', () async {
    // Any four letters are valid Base64, but `test` decodes to bytes
    // that are not text, and `IA==` to a blank, which Watson refuses.
    for (final words in ['test', 'IA==']) {
      final items = await run('base64.ps1', words);
      if (items == null) return;
      expect(items, hasLength(1), reason: words);
    }
  });

  test('password makes passwords as long as asked for', () async {
    final items = await run('password.sh', '12');
    if (items == null) return;
    expect(items, hasLength(5));
    for (final item in items) {
      expect(item.title, hasLength(12));
    }
  });

  test('password gives the usual length for a very long number', () async {
    final items = await run('password.sh', '12345678901234567890123');
    if (items == null) return;
    expect(items, hasLength(5));
    for (final item in items) {
      expect(item.title, hasLength(20));
    }
  });
}
