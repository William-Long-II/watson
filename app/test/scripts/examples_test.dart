import 'dart:convert';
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

  /// What the last [run] printed.
  var printed = '';

  /// Runs the example [name] from [from], the examples folder unless
  /// given, where it is run as it would be from a clone.
  Future<List<ScriptItem>?> run(
    String name,
    String words, {
    Directory? from,
  }) async {
    final where = from ?? folder;
    final script = File('${where.path}/$name').absolute.path;
    final (:program, :arguments) = invocationFor(script, '');
    // The page tells those without Windows PowerShell to give pwsh, so
    // the PowerShell example is run with it where powershell is missing,
    // as on Linux.
    final programs = [program, if (program == 'powershell') 'pwsh'];
    for (final (index, program) in programs.indexed) {
      try {
        printed = await runner.run(
          program,
          arguments,
          query: words,
          // Watson itself gives a script five seconds; a CI machine can
          // be slow to start a program, so the test allows more.
          timeout: const Duration(seconds: 30),
        );
        return parseScriptOutput(printed, folder: where.path);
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
        if (RegExp(r'\.(py|js|ps1|sh)$').hasMatch(file.path))
          file.uri.pathSegments.last,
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
    final items = await run('password.py', '12');
    if (items == null) return;
    expect(items, hasLength(5));
    for (final item in items) {
      expect(item.title, hasLength(12));
    }
    expect(items.map((item) => item.title).toSet(), hasLength(5));
  });

  test('password gives the usual length for a very long number', () async {
    final items = await run('password.py', '12345678901234567890123');
    if (items == null) return;
    expect(items, hasLength(5));
    for (final item in items) {
      expect(item.title, hasLength(20));
    }
  });

  group('todo, run on Enter', () {
    // A copy in a folder of its own, so the list of anyone using the
    // script from their clone is left alone.
    late Directory from;
    late File list;
    setUp(() {
      from = Directory.systemTemp.createTempSync('watson-todo-');
      File('${folder.path}/todo.sh').copySync('${from.path}/todo.sh');
      list = File('${from.path}/todo.txt');
    });
    tearDown(() => from.deleteSync(recursive: true));

    Future<List<ScriptItem>?> todo(String words) =>
        run('todo.sh', words, from: from);

    test('adds the words to its list and prints nothing', () async {
      final items = await todo('buy "oat" milk');
      if (items == null) return;
      expect(printed.trim(), isEmpty);
      expect(list.readAsStringSync(), 'buy "oat" milk\n');
    });

    test('adds a to-do on a line of its own after a list edited by hand '
        'with no newline at the end', () async {
      list.writeAsStringSync('call the bank');
      final items = await todo('buy milk');
      if (items == null) return;
      expect(list.readAsStringSync(), 'call the bank\nbuy milk\n');
    });

    test('with no words lists the to-dos, a row a line', () async {
      list.writeAsStringSync('buy "oat" milk\ncall C:\\home\n');
      final items = await todo('');
      if (items == null) return;
      expect(printed.trim().split('\n'), hasLength(2));
      expect(titles(items), ['buy "oat" milk', r'call C:\home']);
    });

    test('passes over blank lines and lines of only spaces in a list '
        'edited by hand', () async {
      list.writeAsStringSync('\nbuy milk\n   \n\t\r\ncall the bank\r\n\n');
      final items = await todo('');
      if (items == null) return;
      expect(titles(items), ['buy milk', 'call the bank']);
    });

    test('lists the last to-do of a list with no newline at the end', () async {
      list.writeAsStringSync('buy milk\ncall the bank');
      final items = await todo('');
      if (items == null) return;
      expect(titles(items), ['buy milk', 'call the bank']);
    });

    test('with no words and nothing on the list says so', () async {
      final items = await todo('');
      if (items == null) return;
      expect(titles(items), ['Nothing to do']);
    });

    test('with no words and a list of only a blank line says so', () async {
      list.writeAsStringSync('\n');
      final items = await todo('');
      if (items == null) return;
      expect(titles(items), ['Nothing to do']);
    });
  });

  test('files prints each file it finds on a line of its own', () async {
    final home =
        Platform.environment[Platform.isWindows ? 'USERPROFILE' : 'HOME']!;
    final name = 'watson-example-${DateTime.now().microsecondsSinceEpoch}';
    final file = File('$home/$name.txt')..writeAsStringSync('');
    addTearDown(file.deleteSync);

    final items = await run('files.py', name);
    if (items == null) return;
    // One line, read as a row: the line form, not one document.
    expect(printed.trim().split('\n'), hasLength(1));
    expect(jsonDecode(printed.trim()), containsPair('title', '$name.txt'));
    expect(titles(items), ['$name.txt']);
    expect(items.single.action, isA<OpenPath>());
  });

  test('files passes over folders Windows marks as hidden', () async {
    final home = Platform.environment['USERPROFILE']!;
    final name = 'watson-example-${DateTime.now().microsecondsSinceEpoch}';
    final shown = Directory('$home/$name-shown')..createSync();
    final hidden = Directory('$home/$name-hidden')..createSync();
    addTearDown(() {
      shown.deleteSync(recursive: true);
      hidden.deleteSync(recursive: true);
    });
    File('${shown.path}/$name-a.txt').writeAsStringSync('');
    File('${hidden.path}/$name-b.txt').writeAsStringSync('');
    // Hidden as AppData is, by an attribute and not by its name.
    final marked = Process.runSync('attrib', ['+h', hidden.path]);
    expect(marked.exitCode, 0);

    final items = await run('files.py', name);
    if (items == null) return;
    expect(titles(items), unorderedEquals(['$name-shown', '$name-a.txt']));
  }, skip: Platform.isWindows ? false : 'only Windows hides by attribute');
}
