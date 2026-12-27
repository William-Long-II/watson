import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/scripts/script_command.dart';
import 'package:watson/scripts/script_runner.dart';
import 'package:watson/scripts/scripts_source.dart';
import 'package:watson/search/engine.dart';
import 'package:watson/search/result.dart';
import 'package:watson/state/bar_controller.dart';
import 'package:watson/state/icons.dart';
import 'package:watson/state/settings.dart';
import 'package:watson/ui/action_list.dart';
import 'package:watson/ui/app.dart';
import 'package:watson/ui/preview.dart';
import 'package:watson/ui/settings/controls.dart';
import 'package:watson/ui/settings/scripts_page.dart';

import '../support/fakes.dart';

const _case = ScriptCommand(
  name: 'Case',
  keyword: 'case',
  script: r'C:\scripts\case.py',
);

const _lights = ScriptCommand(
  name: 'Lights',
  keyword: 'lights',
  script: r'C:\scripts\lights.py',
  onEnter: true,
);

/// [path] as Watson gives it on this system: with `\` on Windows.
String _system(String path) =>
    Platform.isWindows ? path.replaceAll('/', r'\') : path;

void main() {
  group('how a script is started', () {
    List<String> started(String script, String interpreter) {
      final (:program, :arguments) = invocationFor(script, interpreter);
      return [program, ...arguments];
    }

    test('by the program its extension suggests', testOn: 'windows', () {
      expect(started(r'C:\s\a.py', ''), ['python', r'C:\s\a.py']);
      expect(invocationFor(r'C:\s\a.MJS', '').program, 'node');
      expect(invocationFor(r'C:\s\a.rb', '').program, 'ruby');
      final shell = invocationFor(r'C:\s\a.ps1', '');
      expect(shell.program, 'powershell');
      expect(shell.arguments.sublist(shell.arguments.length - 2), [
        '-File',
        r'C:\s\a.ps1',
      ]);
    });

    test('as a program itself when nothing is suggested', () {
      expect(started(r'C:\s\a.bat', ''), [r'C:\s\a.bat']);
      expect(invocationFor(r'C:\s\tool', '').program, r'C:\s\tool');
    });

    test('by the interpreter given, with its arguments', () {
      expect(started(r'C:\s\a.py', '  py   -3 '), ['py', '-3', r'C:\s\a.py']);
    });
  });

  group('what a script prints', () {
    test('may be one item per line, read as the list is', () {
      final items = parseScriptOutput(
        '{"title": "One", "icon": "🦊", "actions": '
        '[{"type": "open_url", "url": "https://a.test/1"}]}\n'
        '\n'
        '  {"id": 2, "title": "Two", "subtitle": "second"}\r\n',
      );

      expect([for (final item in items) item.title], ['One', 'Two']);
      expect(items[0].icon, isA<ScriptEmoji>());
      expect((items[0].action as OpenUrl).url, 'https://a.test/1');
      expect(items[1].id, '2');
      expect(items[1].subtitle, 'second');
      expect((items[1].action as CopyText).text, 'Two');
    });

    test('a document set out over lines, or on one, is not read as '
        'lines', () {
      expect(scriptPrintsLines('{\n  "items": [{"title": "A"}]\n}'), isFalse);
      expect(scriptPrintsLines('{"items": [{"title": "A"}]}\n'), isFalse);
      expect(scriptPrintsLines('[{"title": "A"}]\n[{"title": "B"}]'), isFalse);
      expect(scriptPrintsLines('{"title": "A"}\n'), isTrue);
      expect(
        [
          for (final item in parseScriptOutput(
            '{\n  "version": 2,\n  "items": [{"title": "A"}]\n}',
          ))
            item.title,
        ],
        ['A'],
      );
    });

    test('a document on one line with a title of its own is read as a '
        'document', () {
      const printed =
          '{"version": 2, "title": "Weather", "items": '
          '[{"title": "A"}, {"title": "B"}]}\n';
      expect(scriptPrintsLines(printed), isFalse);
      expect(
        [for (final item in parseScriptOutput(printed)) item.title],
        ['A', 'B'],
      );
    });

    test('a line that is not an item says which it is', () {
      expect(
        () => parseScriptOutput('{"title": "A"}\n{"title": "B"\n'),
        throwsA(
          isA<ScriptFailure>().having(
            (failure) => failure.message,
            'message',
            startsWith('Line 2 is not JSON'),
          ),
        ),
      );
      expect(
        () => parseScriptOutput('{"title": "A"}\n{"name": "B"}\n'),
        throwsA(
          isA<ScriptFailure>().having(
            (failure) => failure.message,
            'message',
            'Item 2 has no title.',
          ),
        ),
      );
    });

    test('takes at most 50 lines', () {
      final printed = [for (var i = 0; i < 60; i++) '{"title": "$i"}']
          .join('\n');
      expect(parseScriptOutput(printed), hasLength(scriptItemLimit));
    });

    test('is rows, each with what Enter does', () {
      final items = parseScriptOutput('''
        {"version": 1, "items": [
          {"id": "a", "title": "One", "subtitle": "first", "later": true,
           "action": {"type": "open_url", "url": "https://a.test/1"}},
          {"id": 2, "title": "Two",
           "action": {"type": "copy_clipboard", "content": "two!"}},
          {"title": "Three", "action": {"type": "open_file", "path": "~/x.txt"}},
          {"title": "Four"}
        ]}''', home: r'C:\Users\sam');

      expect(
        [for (final item in items) item.title],
        ['One', 'Two', 'Three', 'Four'],
      );
      expect([for (final item in items) item.id], ['a', '2', null, null]);
      expect(items[0].subtitle, 'first');
      expect((items[0].action as OpenUrl).url, 'https://a.test/1');
      expect((items[1].action as CopyText).text, 'two!');
      expect((items[2].action as OpenPath).path, r'C:\Users\sam/x.txt');
      expect((items[3].action as CopyText).text, 'Four');
    });

    test('may give each row an icon: one character, a picture or a file', () {
      final sep = Platform.pathSeparator;
      final items = parseScriptOutput(
        '''
        [{"title": "Fox", "icon": "🦊"},
         {"title": "Family", "icon": "👨‍👩‍👧"},
         {"title": "Star", "icon": " ★ "},
         {"title": "Beside", "icon": "icons/up.PNG"},
         {"title": "Home", "icon": "~/pics/me.jpg"},
         {"title": "Whole", "icon": "C:/Windows/notepad.exe"},
         {"title": "Mac", "icon": "/Applications/Notes.app"},
         {"title": "Blank", "icon": ""},
         {"title": "None"}]''',
        home: r'C:\Users\sam',
        folder: r'C:\scripts',
      );

      expect(
        [for (final item in items) item.icon],
        [
          const ScriptEmoji('🦊'),
          const ScriptEmoji('👨‍👩‍👧'),
          const ScriptEmoji('★'),
          ScriptPicture(
            Platform.isWindows
                ? r'C:\scripts\icons\up.PNG'
                : 'C:\\scripts${sep}icons/up.PNG',
          ),
          ScriptPicture(
            Platform.isWindows
                ? r'C:\Users\sam\pics\me.jpg'
                : r'C:\Users\sam/pics/me.jpg',
          ),
          ScriptFileIcon(
            Platform.isWindows
                ? r'C:\Windows\notepad.exe'
                : 'C:/Windows/notepad.exe',
          ),
          ScriptFileIcon(_system('/Applications/Notes.app')),
          null,
          null,
        ],
      );
      expect(
        () => parseScriptOutput('[{"title": "A", "icon": 3}]'),
        throwsA(
          isA<ScriptFailure>().having(
            (f) => f.message,
            'message',
            'Item 1: icon is not a string.',
          ),
        ),
      );
    });

    test('text a script cut in the middle of an emoji becomes a mark, in '
        'a document or a line at a time', () {
      // What JavaScript prints for "abc 😀".slice(0, 5): half the emoji.
      const half = r'"abc \ud83d"';
      final document = parseScriptOutput(
        '[{"title": $half, "subtitle": $half, "preview": $half}]',
      ).single;
      final line = parseScriptOutput(
        '{"title": $half, "subtitle": $half, "preview": $half}\n'
        '{"title": "B"}\n',
      ).first;
      for (final item in [document, line]) {
        expect(item.title, 'abc \uFFFD');
        expect(item.subtitle, 'abc \uFFFD');
        expect(item.preview, 'abc \uFFFD');
      }
      // A whole emoji is left as it is.
      expect(
        parseScriptOutput(r'[{"title": "\ud83d\ude00"}]').single.title,
        '😀',
      );
    });

    test('may give each row text for the preview pane, in a document or '
        'a line at a time', () {
      final items = parseScriptOutput('''
        [{"title": "A", "preview": "line one\\nline two"},
         {"title": "Blank", "preview": "  "},
         {"title": "None"}]''');
      expect(
        [for (final item in items) item.preview],
        ['line one\nline two', null, null],
      );
      final lines = parseScriptOutput(
        '{"title": "A", "preview": "first"}\n{"title": "B"}\n',
      );
      expect([for (final item in lines) item.preview], ['first', null]);
      expect(
        () => parseScriptOutput('[{"title": "A", "preview": ["x"]}]'),
        throwsA(
          isA<ScriptFailure>().having(
            (f) => f.message,
            'message',
            'Item 1: preview is not a string.',
          ),
        ),
      );
    });

    test('gives an icon path whole and in the system\'s own form', () {
      final windows = Platform.isWindows;
      final home = windows ? r'C:\Users\sam' : '/home/sam';
      final folder = windows ? r'C:\scripts\bin' : '/scripts/bin';
      String? path(String icon) =>
          switch (scriptIcon(icon, home: home, folder: folder)) {
            ScriptFileIcon(:final path) => path,
            _ => null,
          };

      expect(
        [
          for (final icon in [
            '~/x.exe',
            'icons/x.exe',
            './x.exe',
            '../x.exe',
            windows ? 'C:/apps/x.exe' : '/apps/./x.exe',
            if (windows) ...[
              '//server/share/x.exe',
              r'\\server/share/./x.exe',
              r'\\server\share\icons\..\x.exe',
            ],
          ])
            path(icon),
        ],
        windows
            ? [
                r'C:\Users\sam\x.exe',
                r'C:\scripts\bin\icons\x.exe',
                r'C:\scripts\bin\x.exe',
                r'C:\scripts\x.exe',
                r'C:\apps\x.exe',
                r'\\server\share\x.exe',
                r'\\server\share\x.exe',
                r'\\server\share\x.exe',
              ]
            : [
                '/home/sam/x.exe',
                '/scripts/bin/icons/x.exe',
                '/scripts/bin/x.exe',
                '/scripts/x.exe',
                '/apps/x.exe',
              ],
      );
      if (windows) expect(path(r'~\..\x.exe'), r'C:\Users\x.exe');
      if (windows) {
        expect(
          scriptIcon('//server/share/fox.png', folder: folder),
          const ScriptPicture(r'\\server\share\fox.png'),
        );
      }
    });

    test('version 1, with one action an item, still reads', () {
      final items = parseScriptOutput('''
        {"version": 1, "items": [
          {"title": "One",
           "action": {"type": "open_url", "url": "https://a.test/1"}}
        ]}''');

      final item = items.single;
      expect((item.action as OpenUrl).url, 'https://a.test/1');
      expect(item.action.label, 'Open');
      expect(item.more, isEmpty);
    });

    test('an item may list several actions: Enter does the first, and the '
        'rest are in its action list', () {
      final item = parseScriptOutput('''
        {"version": 2, "items": [
          {"title": "Ticket 42",
           "action": {"type": "copy_clipboard", "content": "for old Watson"},
           "actions": [
             {"type": "open_url", "url": "https://a.test/42",
              "label": "Open in browser"},
             {"type": "copy_clipboard", "content": "42", "label": " Copy number "},
             {"type": "open_file", "path": "~/42.txt"},
             {"type": "open_file", "path": "~/42.log", "label": "Open log"}
           ]}
        ]}''', home: r'C:\Users\sam').single;

      expect((item.action as OpenUrl).url, 'https://a.test/42');
      expect(item.action.label, 'Open in browser');
      expect(
        [for (final action in item.more) action.label],
        ['Copy number', 'Open', 'Open log'],
      );
      expect((item.more[0] as CopyText).text, '42');
      expect((item.more[1] as OpenPath).path, r'C:\Users\sam/42.txt');
    });

    test('an empty list of actions leaves the one action', () {
      final item = parseScriptOutput(
        '[{"title": "A", "actions": [], '
        '"action": {"type": "copy_clipboard", "content": "a!"}}]',
      ).single;
      expect((item.action as CopyText).text, 'a!');
      expect(item.more, isEmpty);
      expect(
        (parseScriptOutput('[{"title": "B", "actions": []}]').single.action
                as CopyText)
            .text,
        'B',
      );
    });

    test('may be the list alone, or nothing', () {
      expect(parseScriptOutput('[{"title": "A"}]').single.title, 'A');
      expect(parseScriptOutput('  \n'), isEmpty);
      expect(parseScriptOutput('{"version": 1}'), isEmpty);
    });

    test('is cut off at fifty rows', () {
      final many = [for (var i = 0; i < 80; i++) '{"title": "r$i"}'].join(',');
      expect(parseScriptOutput('[$many]'), hasLength(scriptItemLimit));
    });

    test('says what is wrong when it cannot be read', () {
      String wrong(String printed) {
        try {
          parseScriptOutput(printed);
        } on ScriptFailure catch (failure) {
          return failure.message;
        }
        return 'read';
      }

      expect(wrong('hello'), startsWith('What it printed is not JSON'));
      expect(wrong('7'), startsWith('Expected {"items"'));
      expect(wrong('{"items": 7}'), startsWith('Expected {"items"'));
      expect(wrong('{"version": 3, "items": []}'), contains('version 3'));
      expect(wrong('[{"subtitle": "x"}]'), 'Item 1 has no title.');
      expect(wrong('[{"title": "a"}, 3]'), 'Item 2 is not an object.');
      expect(
        wrong('[{"title": "a", "action": {"type": "run", "cmd": "x"}}]'),
        contains('"run" is not an action'),
      );
      expect(
        wrong('[{"title": "a", "action": {"type": "open_url"}}]'),
        'Item 1: open_url needs "url".',
      );
      expect(
        wrong(
          '[{"title": "a", "action": '
          '{"type": "open_url", "url": "file:///C:/x.exe"}}]',
        ),
        contains('http, https or mailto'),
      );
      expect(
        wrong('[{"title": "a", "actions": {"type": "open_url"}}]'),
        'Item 1: actions is not a list.',
      );
      expect(
        wrong(
          '[{"title": "a", "actions": '
          '[{"type": "copy_clipboard", "content": "x"}, "y"]}]',
        ),
        'Item 1, action 2: action is not an object.',
      );
      expect(
        wrong(
          '[{"title": "a", "actions": '
          '[{"type": "copy_clipboard", "content": "x"}, '
          '{"type": "open_url"}]}]',
        ),
        'Item 1, action 2: open_url needs "url".',
      );
    });
  });

  group('ScriptCommand', () {
    test('says what is wrong with it', () {
      String? problem(ScriptCommand command) => command.problem(
        const [_case],
        reserved: const {'g', 'sn'},
        exists: (path) => path == r'C:\s\a.py',
      );
      ScriptCommand make({
        String keyword = 'x',
        String name = 'X',
        String script = r'C:\s\a.py',
      }) => ScriptCommand(name: name, keyword: keyword, script: script);

      expect(problem(make()), isNull);
      expect(problem(make(keyword: '')), contains('keyword'));
      expect(problem(make(keyword: 'a b')), contains('space'));
      expect(problem(make(name: '')), 'Give it a name.');
      expect(problem(make(script: '')), contains('path of a script'));
      expect(problem(make(keyword: 'g')), contains('already means something'));
      expect(problem(make(keyword: 'case')), contains('another script'));
      expect(
        problem(make(script: r'C:\s\gone.py')),
        r'There is no file at C:\s\gone.py.',
      );
    });

    test('says when the file its icon names is not there', () {
      String? problem(String icon) =>
          ScriptCommand(
            name: 'X',
            keyword: 'x',
            script: r'C:\s\a.py',
            icon: icon,
          ).problem(
            const [],
            found: (path) => path == r'C:\s\up.png',
            home: r'C:\Users\sam',
          );

      expect(problem(''), isNull);
      expect(problem('🦊'), isNull);
      expect(problem(r'C:\s\up.png'), isNull);
      expect(
        problem(r'C:\s\gone.png'),
        r'There is no file at C:\s\gone.png for its icon.',
      );
      expect(
        problem('~/gone.exe'),
        Platform.isWindows
            ? r'There is no file at C:\Users\sam\gone.exe for its icon.'
            : r'There is no file at C:\Users\sam/gone.exe for its icon.',
      );
    });

    test('survives being saved; nonsense is dropped', () {
      const full = ScriptCommand(
        name: 'Case',
        keyword: 'case',
        script: r'C:\s\a.py',
        interpreter: 'py -3',
        icon: '🦊',
        onEnter: true,
      );
      expect(full.toJson()['onEnter'], isTrue);
      expect(ScriptCommand.fromJson(full.toJson()), full);
      expect(ScriptCommand.fromJson(_case.toJson()), _case);
      expect(_case.toJson().containsKey('interpreter'), isFalse);
      expect(_case.toJson().containsKey('icon'), isFalse);
      expect(_case.toJson().containsKey('onEnter'), isFalse);
      expect(ScriptCommand.fromJson({'name': 'A', 'keyword': 'a'}), isNull);
      expect(ScriptCommand.fromJson('nonsense'), isNull);

      final settings = Settings.fromJson(
        const Settings(scripts: [full, _case]).toJson(),
      );
      expect(settings.scripts, [full, _case]);
      expect(Settings.fromJson(const {}).scripts, isEmpty);
    });
  });

  group('ScriptsSource', () {
    late FakeScriptRunner runner;
    late ScriptsSource source;

    setUp(() {
      runner = FakeScriptRunner()
        ..printed = (query) =>
            '[{"title": "${query.toUpperCase()}"}, {"title": "$query!"}]';
      source = ScriptsSource(runner, pause: Duration.zero)
        ..commands = const [_case];
    });

    test(
      'says a script is running, then shows what it printed',
      testOn: 'windows',
      () async {
        final waiting = source.search('case hello world').single;
        expect(waiting.title, 'Running Case…');
        expect(waiting.exclusive, isTrue);
        expect(waiting.action, isA<NoAction>());
        expect(source.waiting, isTrue);

        expect(await source.answer(), isTrue);

        expect(runner.runs.single, [
          'python',
          r'C:\scripts\case.py',
          'hello world',
        ]);
        final rows = source.search('case hello world');
        expect(source.waiting, isFalse);
        expect(
          [for (final row in rows) row.title],
          ['HELLO WORLD', 'hello world!'],
        );
        expect(rows.first.subtitle, 'Case');
        expect(rows.first.kind, ResultKind.script);
        expect(rows.every((row) => row.exclusive && !row.remembered), isTrue);
        expect(rows.first.score, greaterThan(rows.last.score));
      },
    );

    test('rows printed a line at a time are shown as they come', () async {
      final feed = StreamController<String>.broadcast();
      runner.feed = feed.stream;
      var told = 0;
      source.search('case x');
      final answered = source.answer(onMore: () => told++);
      await pumpEventQueue();

      feed.add('{"title": "One"}\n{"title": "Tw');
      await pumpEventQueue();
      expect([for (final row in source.search('case x')) row.title], ['One']);
      expect(told, 1);

      feed.add('o"}\n');
      await pumpEventQueue();
      expect(
        [for (final row in source.search('case x')) row.title],
        ['One', 'Two'],
      );
      expect(told, 2);
      expect(source.waiting, isTrue);

      await feed.close();
      expect(await answered, isTrue);
      expect(
        [for (final row in source.search('case x')) row.title],
        ['One', 'Two'],
      );
      expect(source.waiting, isFalse);
    });

    test(
      'rows still come as they are printed after blank first lines',
      () async {
        final feed = StreamController<String>.broadcast();
        runner.feed = feed.stream;
        source.search('case x');
        final answered = source.answer();
        await pumpEventQueue();

        feed.add('\n');
        await pumpEventQueue();
        feed.add('  \n{"title": "One"}\n');
        await pumpEventQueue();
        expect([for (final row in source.search('case x')) row.title], ['One']);

        await feed.close();
        await answered;
        expect([for (final row in source.search('case x')) row.title], ['One']);
      },
    );

    test('lines are no longer read once the list is full, or when the '
        'output is one document', () async {
      final feed = StreamController<String>.broadcast();
      runner.feed = feed.stream;
      source.search('case x');
      final answered = source.answer();
      await pumpEventQueue();
      for (var i = 0; i < 60; i++) {
        feed.add('{"title": "$i"}\n');
        await pumpEventQueue();
      }
      expect(runner.linesGiven, scriptItemLimit);
      await feed.close();
      await answered;
      expect(source.search('case x'), hasLength(scriptItemLimit));

      final document = StreamController<String>.broadcast();
      runner
        ..feed = document.stream
        ..linesGiven = 0;
      source.search('case y');
      final read = source.answer();
      await pumpEventQueue();
      document.add('{\n  "items": [\n');
      await pumpEventQueue();
      document.add('{"title": "A"}\n]}\n');
      await pumpEventQueue();
      expect(runner.linesGiven, 1);
      await document.close();
      await read;
      expect(source.search('case y').single.title, 'A');
    });

    test('what was shown stays while a run for other words starts, and '
        'the run for words no longer typed is stopped', () async {
      source.search('case a');
      await source.answer();
      expect(
        [for (final row in source.search('case a')) row.title],
        ['A', 'a!'],
      );

      final feed = StreamController<String>.broadcast();
      runner.feed = feed.stream;
      var told = 0;
      // Not Running Case…, which would flash between the two lists.
      expect(
        [for (final row in source.search('case ab')) row.title],
        ['A', 'a!'],
      );
      unawaited(source.answer(onMore: () => told++));
      await pumpEventQueue();

      runner.feed = StreamController<String>.broadcast().stream;
      source.search('case abc');
      unawaited(source.answer());
      await pumpEventQueue();
      expect(runner.stops, 1);
      feed.add('{"title": "late"}\n');
      await pumpEventQueue();
      expect(told, 0);
      expect([
        for (final row in source.search('case abc')) row.title,
      ], isNot(contains('late')));
      await feed.close();
    });

    test(
      'a run printing a line at a time that then goes wrong says so',
      () async {
        final feed = StreamController<String>.broadcast();
        runner.feed = feed.stream;
        source.search('case x');
        final answered = source.answer();
        await pumpEventQueue();
        feed.add('{"title": "One"}\n');
        await pumpEventQueue();
        feed.add('not json\n');
        await pumpEventQueue();
        // What was shown stays until the run ends.
        expect([for (final row in source.search('case x')) row.title], ['One']);

        await feed.close();
        await answered;
        expect(source.search('case x').single.title, 'Case did not work');
      },
    );

    test('a run printing a line at a time that runs too long keeps its rows '
        'and says it was stopped', () async {
      final feed = StreamController<String>.broadcast();
      runner
        ..feed = feed.stream
        ..timesOut = true;
      source.search('case x');
      final answered = source.answer();
      await pumpEventQueue();
      feed.add('{"title": "One"}\n{"title": "Two"}\n');
      await pumpEventQueue();
      await feed.close();
      await answered;

      final rows = source.search('case x');
      expect(
        [for (final row in rows) row.title],
        ['One', 'Two', 'Case was stopped'],
      );
      expect(rows.last.subtitle, 'It was still running after 5 seconds.');
      expect(rows.last.score, lessThan(rows[1].score));
      expect(
        rows.last.action,
        isA<CopyText>().having(
          (copy) => copy.text,
          'text',
          'It was still running after 5 seconds.',
        ),
      );
    });

    test('a run printing a line at a time keeps its rows when it runs too '
        'long on Enter', () async {
      final feed = StreamController<String>.broadcast();
      runner
        ..feed = feed.stream
        ..timesOut = true;
      source.commands = const [_lights];
      final entered = source.enter('lights', 'off');
      await pumpEventQueue();
      feed.add('{"title": "One"}\n');
      await pumpEventQueue();
      await feed.close();

      expect(await entered, EnterRun.listed);
      expect(
        [for (final row in source.search('lights off')) row.title],
        ['One', 'Lights was stopped'],
      );
      expect(
        source.search('lights off').last.subtitle,
        'It was still running after 60 seconds.',
      );
    });

    test('a run that runs too long with a line it could not read says '
        'what was wrong with it', () async {
      final feed = StreamController<String>.broadcast();
      runner
        ..feed = feed.stream
        ..timesOut = true;
      source.search('case x');
      final answered = source.answer();
      await pumpEventQueue();
      // Two pieces, so a row has been given before the bad line comes.
      feed.add('{"title": "One"}\n');
      await pumpEventQueue();
      feed.add('not json\n');
      await pumpEventQueue();
      await feed.close();
      await answered;

      final row = source.search('case x').single;
      expect(row.title, 'Case did not work');
      expect(row.subtitle, startsWith('Line 2 is not JSON'));
    });

    test('a run that prints nothing and runs too long says it did not '
        'work', () async {
      final feed = StreamController<String>.broadcast();
      runner
        ..feed = feed.stream
        ..timesOut = true;
      source.search('case x');
      final answered = source.answer();
      await pumpEventQueue();
      await feed.close();
      await answered;

      final row = source.search('case x').single;
      expect(row.title, 'Case did not work');
      expect(row.subtitle, 'It was still running after 5 seconds.');
    });

    test(
      'a row shows its own icon, else the script\'s from Settings',
      () async {
        runner.printed = (_) =>
            '[{"title": "A", "icon": "🦊"}, {"title": "B"}, '
            '{"title": "C", "icon": "C:/apps/x.exe"}, '
            '{"title": "D", "icon": "C:/pics/d.png"}]';
        source.commands = [
          const ScriptCommand(
            name: 'Case',
            keyword: 'case',
            script: r'C:\scripts\case.py',
            icon: 'C:/apps/case.exe',
          ),
        ];
        source.search('case x');
        await source.answer();
        final rows = source.search('case x');

        expect(
          [for (final row in rows) (row.emoji, row.iconPath, row.picturePath)],
          [
            ('🦊', null, null),
            (null, _system('C:/apps/case.exe'), null),
            (null, _system('C:/apps/x.exe'), null),
            (null, null, _system('C:/pics/d.png')),
          ],
        );
        // So does the row that offers the script.
        expect(
          source.search('case').single.iconPath,
          _system('C:/apps/case.exe'),
        );
      },
    );

    test('a row keeps both its icon and its action list', () async {
      runner.printed = (_) =>
          '{"version": 2, "items": [{"title": "A", "icon": "🦊", '
          '"actions": [{"type": "open_url", "url": "https://a.test"}, '
          '{"type": "copy_clipboard", "content": "a"}]}]}';
      source.commands = [_case];
      source.search('case x');
      await source.answer();
      final row = source.search('case x').single;

      expect(row.emoji, '🦊');
      expect([for (final action in row.more) action.label], ['Copy']);
    });

    test('a row carries its preview, also while kept for the words '
        'typed before', () async {
      runner.printed = (query) =>
          '[{"title": "A", "preview": "about $query"}, {"title": "B"}]';
      source.commands = [_case];
      source.search('case x');
      await source.answer();
      final rows = source.search('case x');
      expect([for (final row in rows) row.preview], ['about x', null]);
      expect(previewOf(rows.first), isA<TextPreview>());

      runner.feed = StreamController<String>.broadcast().stream;
      final kept = source.search('case xy');
      expect(kept.first.id, startsWith(keptRowPrefix));
      expect(kept.first.preview, 'about x');
    });

    test('gives each file whose icon a row shows once', () async {
      runner.printed = (_) =>
          '[{"title": "A", "icon": "C:/apps/x.exe"}, {"title": "B"}]';
      source.commands = [
        const ScriptCommand(
          name: 'Case',
          keyword: 'case',
          script: r'C:\scripts\case.py',
          icon: 'C:/apps/case.exe',
        ),
      ];
      expect(source.newIconPaths(), [_system('C:/apps/case.exe')]);
      source.search('case x');
      await source.answer();
      expect(source.newIconPaths(), [_system('C:/apps/x.exe')]);
      expect(source.newIconPaths(), isEmpty);
    });

    test('runs with no words after the keyword and a space', () async {
      source.search('case ');
      await source.answer();
      expect(runner.runs.single.last, '');
    });

    test('does not run for the keyword alone, or a longer word', () async {
      expect(source.search('casement'), isEmpty);
      expect(source.waiting, isFalse);
      expect(await source.answer(), isFalse);
      expect(runner.runs, isEmpty);

      final offered = source.search('case').single;
      expect(offered.title, 'Case');
      expect(offered.subtitle, 'Type case and a space');
      expect((offered.action as ShowQuery).query, 'case ');
      expect(offered.exclusive, isFalse);
    });

    test('is found by its name', () {
      source.commands = const [
        ScriptCommand(name: 'Weather', keyword: 'wx', script: r'C:\s\w.py'),
      ];
      expect(source.search('weat').single.title, 'Weather');
      expect(source.search('wtr'), isEmpty);
    });

    test('does not run again for words already answered', () async {
      source.search('case a');
      await source.answer();
      source.search('case b');
      await source.answer();
      source.search('case a');

      expect(source.waiting, isFalse);
      expect(runner.runs, hasLength(2));

      source.forget();
      source.search('case a');
      expect(source.waiting, isTrue);
    });

    test('an answer for words typed over is kept but not shown', () async {
      runner.hold = Completer<void>();
      source.search('case a');
      final first = source.answer();
      await pumpEventQueue();
      source.search('case ab');
      final second = source.answer();
      runner.hold!.complete();

      expect(await first, isFalse);
      expect(await second, isTrue);
      expect(source.search('case ab').first.title, 'AB');
    });

    test('with a pause, only the last words typed are run', () async {
      final slow = ScriptsSource(
        runner,
        pause: const Duration(milliseconds: 20),
      )..commands = const [_case];
      slow.search('case a');
      final first = slow.answer();
      slow.search('case ab');
      final second = slow.answer();

      expect(await first, isFalse);
      expect(await second, isTrue);
      expect(runner.runs.single.last, 'ab');
    });

    test('a failure is one row, and Enter copies all of it', () async {
      runner.failure = 'Status 1: Traceback\n  File "case.py", line 3';
      source.search('case x');
      await source.answer();

      final row = source.search('case x').single;
      expect(row.title, 'Case did not work');
      expect(row.subtitle, 'Status 1: Traceback');
      expect(
        (row.action as CopyText).text,
        'Status 1: Traceback\n  File "case.py", line 3',
      );
    });

    test('a long failure is cut for its row, never inside an emoji', () async {
      runner.failure = '${'a' * 198}😀 and more';
      source.search('case x');
      await source.answer();

      expect(source.search('case x').single.subtitle, '${'a' * 198}…');
    });

    test('so is output that cannot be read', () async {
      runner.printed = (_) => 'not json';
      source.search('case x');
      await source.answer();

      final row = source.search('case x').single;
      expect(row.title, 'Case did not work');
      expect(row.subtitle, startsWith('What it printed is not JSON'));
    });

    test('nothing printed is said to be nothing found', () async {
      runner.printed = (_) => '';
      source.search('case x');
      await source.answer();

      final row = source.search('case x').single;
      expect(row.title, 'Case found nothing');
      expect(row.action, isA<NoAction>());
    });

    test('one set to run on Enter is offered, and run only when asked, '
        'with a minute to finish', () async {
      source.commands = const [_lights];

      final offer = source.search('lights off').single;
      expect(offer.title, 'Run Lights');
      expect(offer.subtitle, 'Enter runs it with “off”');
      expect(offer.exclusive, isTrue);
      final action = offer.action as RunScript;
      expect((action.keyword, action.words), ('lights', 'off'));
      expect(source.waiting, isFalse);
      expect(await source.answer(), isFalse);
      expect(runner.runs, isEmpty);

      runner.hold = Completer<void>();
      final ran = source.enter('lights', 'off');
      expect(source.search('lights off').single.title, 'Running Lights…');
      runner.hold!.complete();

      expect(await ran, EnterRun.listed);
      expect(runner.timeouts, [const Duration(minutes: 1)]);
      expect(
        [for (final row in source.search('lights off')) row.title],
        ['OFF', 'off!'],
      );
    });

    test('what a run on Enter gave is shown until something else is '
        'typed', () async {
      source.commands = const [_lights];
      await source.enter('lights', 'off');

      source.search('lights of');
      expect(source.search('lights off').single.title, 'Run Lights');
      expect(runner.runs, hasLength(1));
    });

    test('a run on Enter whose words are typed over is not shown when it '
        'ends', () async {
      source.commands = const [_lights, _case];
      runner.hold = Completer<void>();
      final ran = source.enter('lights', 'off');
      source.search('cas');
      runner.hold!.complete();

      expect(await ran, EnterRun.replaced);
      expect(source.search('lights off').single.title, 'Run Lights');
      expect(runner.stops, 0);
    });

    test('a run on Enter that prints nothing is done', () async {
      source.commands = const [_lights];
      runner.printed = (_) => '';

      expect(await source.enter('lights', ''), EnterRun.done);
      expect(source.search('lights ').single.title, 'Lights is done');
    });

    test('a run on Enter that fails says so', () async {
      source.commands = const [_lights];
      runner.failure = 'No bulbs found';

      expect(await source.enter('lights', 'on'), EnterRun.listed);
      final row = source.search('lights on').single;
      expect(row.title, 'Lights did not work');
      expect(row.subtitle, 'No bulbs found');
    });

    test('a second Enter replaces what the first will show', () async {
      source.commands = const [_lights];
      runner.hold = Completer<void>();
      final first = source.enter('lights', 'on');
      final second = source.enter('lights', 'off');
      runner.hold!.complete();

      expect(await first, EnterRun.replaced);
      expect(await second, EnterRun.listed);
      expect(source.search('lights off').first.title, 'OFF');
    });
  });

  group('in the bar', () {
    late Fakes fakes;
    late ProviderContainer container;

    BarState state() => container.read(barControllerProvider);
    BarController controller() =>
        container.read(barControllerProvider.notifier);
    List<String> titles() => [
      for (final result in state().results) result.title,
    ];

    setUp(() async {
      fakes = Fakes(apps: ['Case Studies'])
        ..settings.write(const Settings(webOffer: false, scripts: [_case]))
        ..scripts.printed = (query) =>
            '{"items": [{"title": "$query-kebab", "action": '
            '{"type": "open_url", "url": "https://a.test/$query"}}]}';
      container = ProviderContainer(overrides: fakes.overrides);
      addTearDown(container.dispose);
      await controller().start();
      fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
      await pumpEventQueue();
    });

    test('the rows arrive without another key being pressed', () async {
      controller().setQuery('case big');
      expect(titles(), ['Running Case…']);

      await pumpEventQueue();

      expect(titles(), ['big-kebab']);
      expect(state().sections.single.title, 'Scripts');
    });

    test(
      'the icon of a file a row names is read once, with the rest',
      () async {
        fakes.scripts.printed = (_) =>
            '[{"title": "A", "icon": "C:/tools/x.exe"}, '
            '{"title": "B", "icon": "C:/tools/gone.exe"}]';
        fakes.icons.icons[_system('C:/tools/x.exe')] = IconPixels(
          Uint8List(4),
          1,
          1,
        );
        controller().setQuery('case big');
        await pumpEventQueue();
        controller().setQuery('case big ');
        await pumpEventQueue();

        final asked = [
          for (final paths in fakes.icons.asked)
            for (final path in paths)
              if (path.startsWith(_system('C:/tools/'))) path,
        ];
        // The OS has no icon for gone.exe, and is not asked again.
        expect(asked, [
          _system('C:/tools/x.exe'),
          _system('C:/tools/gone.exe'),
        ]);
        await untilIcon(container, _system('C:/tools/x.exe'));
        expect(
          container.read(iconsProvider).keys,
          contains(_system('C:/tools/x.exe')),
        );
      },
    );

    test('Enter does what the row asked', () async {
      controller().setQuery('case big');
      await pumpEventQueue();

      await controller().openSelected();

      expect(fakes.opener.opened, ['https://a.test/big']);
      expect(fakes.window.hides, 1);
    });

    test('the other actions a row lists are in its action list', () async {
      fakes.scripts.printed = (query) =>
          '{"version": 2, "items": [{"title": "$query", "actions": ['
          '{"type": "open_url", "url": "https://a.test/$query"}, '
          '{"type": "copy_clipboard", "content": "$query!", '
          '"label": "Copy name"}]}]}';
      controller().setQuery('case big');
      await pumpEventQueue();

      final row = state().selectedResult!;
      expect([for (final action in row.more) action.label], ['Copy name']);
      await controller().openSelected(row.more.single);

      expect(fakes.clipboard.copied, ['big!']);
      expect(fakes.opener.opened, isEmpty);
    });

    test('rows that come late do not replace what is typed now', () async {
      fakes.scripts.hold = Completer<void>();
      controller().setQuery('case big');
      await pumpEventQueue();
      controller().setQuery('cas');
      fakes.scripts.hold!.complete();
      await pumpEventQueue();

      expect(state().query, 'cas');
      expect(titles(), contains('Case Studies'));
      expect(titles(), isNot(contains('big-kebab')));
    });

    test('the same words with a space after them still get their '
        'rows', () async {
      fakes.scripts.hold = Completer<void>();
      controller().setQuery('case big');
      await pumpEventQueue();
      controller().setQuery('case big ');
      fakes.scripts.hold!.complete();
      await pumpEventQueue();

      expect(titles(), ['big-kebab']);
      expect(fakes.scripts.runs, hasLength(1));
    });

    test('a run that runs too long after the most rows shown still shows '
        'that it was stopped, last', () async {
      final feed = StreamController<String>.broadcast();
      fakes.scripts
        ..feed = feed.stream
        ..timesOut = true;
      controller().setQuery('case big');
      await pumpEventQueue();
      feed.add([for (var n = 1; n <= 60; n++) '{"title": "Row $n"}\n'].join());
      await pumpEventQueue();
      await feed.close();
      await pumpEventQueue();

      expect(titles(), hasLength(SearchEngine.limit));
      expect(titles().last, 'Case was stopped');
      expect(titles()[SearchEngine.limit - 2], 'Row ${SearchEngine.limit - 1}');
    });

    test('a line arriving leaves the highlight where it is throughout, '
        'so an open action list stays open', () async {
      final feed = StreamController<String>.broadcast();
      fakes.scripts.feed = feed.stream;
      controller().setQuery('case big');
      await pumpEventQueue();
      feed.add('{"title": "One"}\n{"title": "Two"}\n');
      await pumpEventQueue();
      controller().move(1);

      final seen = <int>[];
      container.listen(
        barControllerProvider.select((state) => state.selected),
        (_, selected) => seen.add(selected),
      );
      feed.add('{"title": "Three"}\n');
      await pumpEventQueue();
      expect(titles(), ['One', 'Two', 'Three']);
      expect(seen, isEmpty);
      await feed.close();
    });

    test('rows kept from the words typed before do nothing, and the '
        'highlight goes to the top when the new rows come', () async {
      fakes.scripts.printed = (query) =>
          '{"items": [{"title": "$query one", "action": {"type": '
          '"open_url", "url": "https://a.test/$query"}}, '
          '{"title": "$query two"}, {"title": "$query three"}]}';
      controller().setQuery('case london');
      await pumpEventQueue();
      expect(titles(), ['london one', 'london two', 'london three']);

      fakes.scripts.hold = Completer<void>();
      controller().setQuery('case paris');
      await pumpEventQueue();
      expect(titles(), ['london one', 'london two', 'london three']);
      expect(state().selectedResult!.subtitle, 'Waiting for the new words…');
      expect(state().selectedResult!.more, isEmpty);
      await controller().openSelected();
      expect(fakes.opener.opened, isEmpty);
      expect(state().visible, isTrue);

      controller().move(2);
      fakes.scripts.hold!.complete();
      await pumpEventQueue();
      expect(titles(), ['paris one', 'paris two', 'paris three']);
      expect(state().selected, 0);
      await controller().openSelected();
      expect(fakes.opener.opened, ['https://a.test/paris']);
    });

    test('lines join the list without moving the highlight', () async {
      final feed = StreamController<String>.broadcast();
      fakes.scripts.feed = feed.stream;
      controller().setQuery('case big');
      await pumpEventQueue();
      expect(titles(), ['Running Case…']);

      feed.add('{"title": "One"}\n{"title": "Two"}\n');
      await pumpEventQueue();
      expect(titles(), ['One', 'Two']);
      controller().move(1);

      feed.add('{"title": "Three"}\n');
      await pumpEventQueue();
      expect(titles(), ['One', 'Two', 'Three']);
      expect(state().selected, 1);

      await feed.close();
      await pumpEventQueue();
      expect(titles(), ['One', 'Two', 'Three']);
      expect(state().selected, 1);
    });

    test('the rows shown stay while the next words run', () async {
      controller().setQuery('case big');
      await pumpEventQueue();
      expect(titles(), ['big-kebab']);

      fakes.scripts.hold = Completer<void>();
      controller().setQuery('case bigg');
      expect(titles(), ['big-kebab']);
      await pumpEventQueue();
      expect(titles(), ['big-kebab']);

      fakes.scripts.hold!.complete();
      await pumpEventQueue();
      expect(titles(), ['bigg-kebab']);
    });

    test('a script run on Enter shows its lines as they come', () async {
      container.read(settingsProvider.notifier).setScripts(const [_lights]);
      final feed = StreamController<String>.broadcast();
      fakes.scripts.feed = feed.stream;
      controller().setQuery('lights all');
      final entered = controller().openSelected();
      await pumpEventQueue();
      feed.add('{"title": "Kitchen off"}\n');
      await pumpEventQueue();
      expect(titles(), ['Kitchen off']);

      feed.add('{"title": "Hall off"}\n');
      await feed.close();
      await entered;
      expect(titles(), ['Kitchen off', 'Hall off']);
      expect(fakes.window.hides, 0);
    });

    test('its words typed again show the lines it printed meanwhile, and '
        'those after', () async {
      container.read(settingsProvider.notifier).setScripts(const [_lights]);
      final feed = StreamController<String>.broadcast();
      fakes.scripts.feed = feed.stream;
      controller().setQuery('lights all');
      final entered = controller().openSelected();
      await pumpEventQueue();
      controller().setQuery('cas');
      feed.add('{"title": "Kitchen off"}\n');
      await pumpEventQueue();
      controller().setQuery('lights all');
      expect(titles(), ['Kitchen off']);

      feed.add('{"title": "Hall off"}\n');
      await pumpEventQueue();
      expect(titles(), ['Kitchen off', 'Hall off']);
      await feed.close();
      await entered;
      expect(titles(), ['Kitchen off', 'Hall off']);
      expect(fakes.scripts.runs, hasLength(1));
    });

    test('a run nobody is waiting for is stopped', () async {
      fakes.scripts.hold = Completer<void>();
      controller().setQuery('case big');
      await pumpEventQueue();
      controller().setQuery('cas');
      await pumpEventQueue();

      expect(fakes.scripts.stops, 1);
      fakes.scripts.hold!.complete();
    });

    test('a run that fails as nobody planned says so, and is not left '
        'running', () async {
      fakes.scripts.surprise = const FileSystemException('no room');
      controller().setQuery('case big');
      await pumpEventQueue();

      expect(titles().single, isNot(startsWith('Running')));

      fakes.scripts.surprise = null;
      controller().setQuery('case other');
      await pumpEventQueue();
      expect(titles(), ['other-kebab']);
    });

    test('a list is asked for again when the bar is next opened', () async {
      controller().setQuery('case ');
      await pumpEventQueue();
      await controller().dismiss();
      fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
      controller().setQuery('case ');
      await pumpEventQueue();

      expect(fakes.scripts.runs, hasLength(2));
    });

    test('a script set to run on Enter runs on Enter, and shows what it '
        'printed', () async {
      container.read(settingsProvider.notifier).setScripts(const [_lights]);
      controller().setQuery('lights big');
      await pumpEventQueue();
      expect(titles(), ['Run Lights']);
      expect(fakes.scripts.runs, isEmpty);

      fakes.scripts.hold = Completer<void>();
      final entered = controller().openSelected();
      expect(titles(), ['Running Lights…']);
      fakes.scripts.hold!.complete();
      await entered;

      expect(titles(), ['big-kebab']);
      expect(fakes.window.hides, 0);
      expect(fakes.scripts.runs, hasLength(1));
    });

    test('one that prints nothing closes the bar when done', () async {
      container.read(settingsProvider.notifier).setScripts(const [_lights]);
      fakes.scripts.printed = (_) => '';
      controller().setQuery('lights off');
      await controller().openSelected();

      expect(fakes.window.hides, 1);
    });

    test('a run on Enter is not stopped by what is typed next', () async {
      container.read(settingsProvider.notifier).setScripts(const [_lights]);
      controller().setQuery('lights off');
      fakes.scripts.hold = Completer<void>();
      final entered = controller().openSelected();
      controller().setQuery('cas');
      await pumpEventQueue();
      expect(fakes.scripts.stops, 0);

      fakes.scripts.hold!.complete();
      await entered;
      expect(state().query, 'cas');
      expect(fakes.window.hides, 0);
    });

    test('a space typed while it runs still gets what it printed', () async {
      container.read(settingsProvider.notifier).setScripts(const [_lights]);
      controller().setQuery('lights off');
      fakes.scripts.hold = Completer<void>();
      final entered = controller().openSelected();
      controller().setQuery('lights off ');
      fakes.scripts.hold!.complete();
      await entered;

      expect(titles(), ['off-kebab']);
    });

    test('a space typed while it runs still closes the bar when it '
        'printed nothing', () async {
      container.read(settingsProvider.notifier).setScripts(const [_lights]);
      fakes.scripts.printed = (_) => '';
      controller().setQuery('lights off');
      fakes.scripts.hold = Completer<void>();
      final entered = controller().openSelected();
      controller().setQuery('lights off ');
      fakes.scripts.hold!.complete();
      await entered;

      expect(fakes.window.hides, 1);
    });

    test('one that prints nothing leaves Settings open, if opened while '
        'it ran', () async {
      container.read(settingsProvider.notifier).setScripts(const [_lights]);
      fakes.scripts.printed = (_) => '';
      controller().setQuery('lights off');
      fakes.scripts.hold = Completer<void>();
      final entered = controller().openSelected();
      controller().openSettings();
      fakes.scripts.hold!.complete();
      await entered;

      expect(fakes.window.hides, 0);
      expect(state().page, BarPage.settings);
      expect(state().visible, isTrue);
    });

    test('the same words typed again while it runs show it running, and '
        'do not start it twice', () async {
      container.read(settingsProvider.notifier).setScripts(const [_lights]);
      controller().setQuery('lights off');
      fakes.scripts.hold = Completer<void>();
      final entered = controller().openSelected();
      controller().setQuery('cas');
      controller().setQuery('lights off');
      expect(titles(), ['Running Lights…']);

      await controller().openSelected();
      expect(fakes.scripts.runs, hasLength(1));

      fakes.scripts.hold!.complete();
      await entered;
      expect(titles(), ['off-kebab']);
    });

    test('the keyword alone offers the script beside what matches', () {
      controller().setQuery('case');

      expect(titles(), containsAll(['Case', 'Case Studies']));
      expect(fakes.scripts.runs, isEmpty);
    });
  });

  group('in the window', () {
    Future<Fakes> showRow(WidgetTester tester, String printed) async {
      // The real window is 720 x 468 logical pixels and never resizes.
      tester.view.physicalSize = const Size(720, 468);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final fakes = Fakes()
        ..settings.write(const Settings(webOffer: false, scripts: [_case]))
        ..scripts.printed = (_) => printed;
      final container = ProviderContainer(overrides: fakes.overrides);
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const WatsonApp(),
        ),
      );
      await container.read(barControllerProvider.notifier).start();
      fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'case big');
      await tester.pumpAndSettle();
      return fakes;
    }

    testWidgets('Ctrl+P shows the preview a row gives', (tester) async {
      await showRow(
        tester,
        '[{"title": "Big", "preview": "big\\nin full"}, {"title": "Plain"}]',
      );
      expect(find.text('Preview'), findsOneWidget);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(PreviewPane),
          matching: find.text('big\nin full'),
        ),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(find.text('Nothing to preview'), findsOneWidget);
    });

    testWidgets('a row and its preview draw when the script cut an emoji '
        'in half', (tester) async {
      await showRow(
        tester,
        r'[{"title": "Big \ud83d", "subtitle": "sub \ud83d", '
        r'"preview": "abc \ud83d"}]',
      );
      expect(find.text('Big \uFFFD'), findsOneWidget);
      expect(find.text('sub \uFFFD'), findsOneWidget);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        find.descendant(
          of: find.byType(PreviewPane),
          matching: find.text('abc \uFFFD'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a long action list scrolls, keeping the chosen one in view', (
      tester,
    ) async {
      final links = [
        for (var i = 1; i <= 20; i++)
          '{"type": "open_url", "url": "https://a.test/$i", '
              '"label": "Link $i"}',
      ];
      final fakes = await showRow(
        tester,
        '{"version": 2, "items": [{"title": "Big", '
        '"actions": [${links.join(', ')}]}]}',
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();

      final window = Offset.zero & const Size(720, 468);
      final rows = tester.getRect(
        find.descendant(
          of: find.byType(ActionList),
          matching: find.byType(ListView),
        ),
      );
      bool inView(String label) {
        final row = tester.getRect(
          find.descendant(
            of: find.byType(ActionList),
            matching: find.text(label),
          ),
        );
        return rows.contains(row.topLeft) && rows.contains(row.bottomRight);
      }

      expect(window.contains(rows.bottomRight), isTrue);
      final search = tester.getRect(find.text('Search actions'));
      expect(window.contains(search.bottomRight), isTrue);
      expect(inView('Link 1'), isTrue);

      // ↑ from the first comes round to the last, out of sight until now.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(inView('Link 20'), isTrue);
      expect(
        find.descendant(
          of: find.byType(ActionList),
          matching: find.text('Link 1'),
        ),
        findsNothing,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(fakes.opener.opened, ['https://a.test/20']);
    });

    testWidgets('a long label beside Enter is cut short on one line', (
      tester,
    ) async {
      final label = ('Open the forecast for the whole of next week ' * 2)
          .trim();
      await showRow(
        tester,
        '{"version": 2, "items": [{"title": "London", '
        '"actions": [{"type": "open_url", "url": "https://a.test/", '
        '"label": "$label"}]}]}',
      );

      // An overflowing row would have failed the test already. The
      // footer names it too, and must leave room for the hints after it.
      final shown = find.text(label);
      expect(shown, findsNWidgets(2));
      for (final text in tester.widgetList<Text>(shown)) {
        expect(text.maxLines, 1);
        expect(text.overflow, TextOverflow.ellipsis);
      }
      for (final element in shown.evaluate()) {
        expect(element.size!.width, lessThanOrEqualTo(160));
      }
      expect(find.text('Close'), findsOneWidget);
    });
  });

  group('the Scripts page', () {
    late Fakes fakes;
    late ProviderContainer container;

    Future<void> pumpPage(WidgetTester tester) async {
      tester.view.physicalSize = const Size(720, 468);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      fakes = Fakes()..existing.add(r'C:\scripts\case.py');
      container = ProviderContainer(overrides: fakes.overrides);
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const WatsonApp(),
        ),
      );
      await container.read(barControllerProvider.notifier).start();
      fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.comma);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Scripts'));
      await tester.pumpAndSettle();
    }

    final fields = find.byType(TextField, skipOffstage: false);

    Future<void> press(WidgetTester tester, Finder finder) async {
      await tester.pump();
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    String runs(WidgetTester tester) => tester
        .widget<Text>(
          find.descendant(
            of: find.byKey(const ValueKey('script-runs'), skipOffstage: false),
            matching: find.byType(Text, skipOffstage: false),
          ),
        )
        .data!;

    testWidgets('a script is added, changed and removed', (tester) async {
      await pumpPage(tester);
      expect(find.text('No scripts'), findsOneWidget);

      await tester.enterText(fields.at(0), 'Case');
      await tester.enterText(fields.at(1), 'Change case');
      await press(tester, find.text('Add'));
      expect(find.text('Give it the path of a script.'), findsOneWidget);

      // As Explorer's "Copy as path" gives it.
      await tester.enterText(fields.at(2), r'"C:\scripts\case.py"');
      await press(tester, find.text('Add'));
      final added = fakes.settings.read().scripts.single;
      expect((added.keyword, added.name), ('case', 'Change case'));
      expect(added.script, r'C:\scripts\case.py');

      await press(tester, find.bySemanticsLabel('Change Change case'));
      await tester.enterText(fields.at(3), 'py -3');
      await press(tester, find.text('Save'));
      expect(fakes.settings.read().scripts.single.interpreter, 'py -3');

      await press(tester, find.bySemanticsLabel('Remove Change case'));
      expect(fakes.settings.read().scripts, isEmpty);
    });

    testWidgets(
      'it says what will be run, as it is typed',
      skip: !Platform.isWindows,
      (tester) async {
        await pumpPage(tester);
        expect(find.byKey(const ValueKey('script-runs')), findsNothing);

        await tester.enterText(fields.at(2), r'C:\scripts\case.py');
        await tester.pump();
        expect(
          runs(tester),
          r'Runs python C:\scripts\case.py “what is typed after the keyword”',
        );

        await tester.enterText(fields.at(0), 'case');
        await tester.enterText(fields.at(3), 'py -3');
        await tester.pump();
        expect(
          runs(tester),
          r'Runs py -3 C:\scripts\case.py “what is typed after case”',
        );

        await tester.enterText(fields.at(2), r'C:\scripts\gone.py');
        await tester.pump();
        expect(runs(tester), r'There is no file at C:\scripts\gone.py');
      },
    );

    testWidgets('a script may be given an icon, if its file is there', (
      tester,
    ) async {
      await pumpPage(tester);
      await tester.enterText(fields.at(0), 'case');
      await tester.enterText(fields.at(1), 'Change case');
      await tester.enterText(fields.at(2), r'C:\scripts\case.py');
      await tester.enterText(fields.at(4), r'"C:\scripts\gone.png"');
      await press(tester, find.text('Add'));
      expect(
        find.text(r'There is no file at C:\scripts\gone.png for its icon.'),
        findsOneWidget,
      );
      expect(fakes.settings.read().scripts, isEmpty);

      await tester.enterText(fields.at(4), '🦊');
      await press(tester, find.text('Add'));
      expect(fakes.settings.read().scripts.single.icon, '🦊');

      // Change fills it in, over whatever the field held, so saving
      // keeps it.
      await tester.enterText(fields.at(4), '🐙');
      await press(tester, find.bySemanticsLabel('Change Change case'));
      expect(tester.widget<TextField>(fields.at(4)).controller!.text, '🦊');
      await tester.enterText(fields.at(3), 'py -3');
      await press(tester, find.text('Save'));
      final saved = fakes.settings.read().scripts.single;
      expect((saved.interpreter, saved.icon), ('py -3', '🦊'));
    });

    testWidgets('the example scripts are a click away', (tester) async {
      await pumpPage(tester);
      final row = find.ancestor(
        of: find.text('Example scripts'),
        matching: find.byType(SettingsRow),
      );
      await press(
        tester,
        find.descendant(of: row, matching: find.text('Open')),
      );

      expect(fakes.opener.opened, [exampleScriptsPage]);
    });

    testWidgets('a script may be set to run only on Enter', (tester) async {
      await pumpPage(tester);
      await tester.enterText(fields.at(0), 'lights');
      await tester.enterText(fields.at(1), 'Lights');
      await tester.enterText(fields.at(2), r'C:\scripts\case.py');
      final toggle = find.bySemanticsLabel('Run it only when Enter is pressed');
      await press(tester, toggle);
      await press(tester, find.text('Add'));
      expect(fakes.settings.read().scripts.single.onEnter, isTrue);

      // Change shows it set, so saving keeps it; turned off, it is off.
      await press(tester, find.bySemanticsLabel('Change Lights'));
      await press(tester, toggle);
      await press(tester, find.text('Save'));
      expect(fakes.settings.read().scripts.single.onEnter, isFalse);
    });

    testWidgets('a keyword in use elsewhere is not accepted', (tester) async {
      await pumpPage(tester);
      await tester.enterText(fields.at(1), 'Change case');
      await tester.enterText(fields.at(2), r'C:\scripts\case.py');

      // A list of Watson's own, and a web search it came with.
      for (final keyword in ['sc', 'g']) {
        await tester.enterText(fields.at(0), keyword);
        await press(tester, find.text('Add'));
        expect(
          find.text('“$keyword” already means something in the bar.'),
          findsOneWidget,
        );
      }
      expect(fakes.settings.read().scripts, isEmpty);
    });
  });

  testWidgets('a row shows its emoji; a picture that is not there shows '
      'the Scripts icon', (tester) async {
    tester.view.physicalSize = const Size(720, 468);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final gone = '${Directory.systemTemp.path}/watson-no-such-icon.png';
    final fakes = Fakes()
      ..settings.write(const Settings(webOffer: false, scripts: [_case]))
      ..scripts.printed = (_) =>
          '[{"title": "Fox", "icon": "🦊"}, {"title": "Gone", "icon": '
          '${jsonEncode(gone)}}]';
    final container = ProviderContainer(overrides: fakes.overrides);
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const WatsonApp()),
    );
    final controller = container.read(barControllerProvider.notifier);
    await controller.start();
    fakes.window.emit(const BarShown(nativeMs: 0, tookFocus: true));
    await tester.pumpAndSettle();
    controller.setQuery('case x');
    await tester.pumpAndSettle();
    // The picture is read off the disk, which the test clock does not
    // wait for.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();

    expect(find.text('🦊'), findsOneWidget);
    final gonesRow = find.ancestor(
      of: find.text('Gone'),
      matching: find.byType(ChoiceRow),
    );
    expect(
      find.descendant(
        of: gonesRow,
        matching: find.byIcon(Icons.terminal_rounded),
      ),
      findsOneWidget,
    );
  });

  group('a real script', () {
    late Directory folder;
    const runner = ProcessScriptRunner();

    setUp(() => folder = Directory.systemTemp.createTempSync('watson-script'));
    tearDown(() => folder.deleteSync(recursive: true));

    Future<String> run(String body, {String query = 'x'}) {
      final script = File('${folder.path}\\s.bat')
        ..writeAsStringSync('@echo off\r\n$body\r\n');
      return runner.run(
        script.path,
        const [],
        query: query,
        timeout: const Duration(seconds: 10),
      );
    }

    /// Waits for [happened], failing if it has not after 30 seconds.
    Future<void> until(bool Function() happened) async {
      final clock = Stopwatch()..start();
      while (!happened()) {
        if (clock.elapsed > const Duration(seconds: 30)) {
          fail('It did not happen within 30 seconds.');
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }

    test('is given the query, and run in its own folder', () async {
      final printed = await run('echo %WATSON_QUERY%/%CD%', query: 'word');
      expect(printed.trim(), 'word/${folder.path}');
    });

    test('the words are never part of the command it is started by', () async {
      // Each would start a second command were it read by the shell.
      for (final query in ['a&echo MORE', 'a"&echo MORE', 'a|echo MORE']) {
        final printed = await run('echo [%1]', query: query);
        expect(printed.trim(), '[]', reason: query);
      }
    });

    test('that leaves something running behind it is not waited on', () async {
      // The helper has the script's output for as long as it runs, and
      // runs until it is told to stop, so the script returning at all
      // shows the runner did not wait for it: no clock is needed.
      final started = File('${folder.path}\\started');
      final stop = File('${folder.path}\\stop');
      final gone = File('${folder.path}\\gone');
      File('${folder.path}\\helper.bat').writeAsStringSync(
        '@echo off\r\n'
        // Out of the folder, so it can be taken away afterwards.
        'cd /d "%TEMP%"\r\n'
        'echo.>"${started.path}"\r\n'
        ':wait\r\n'
        'if exist "${stop.path}" goto end\r\n'
        'ping -n 2 127.0.0.1 >nul\r\n'
        'goto wait\r\n'
        ':end\r\n'
        'echo.>"${gone.path}"\r\n',
      );
      addTearDown(() async {
        stop.writeAsStringSync('');
        await until(gone.existsSync);
        // cmd can still have the folder's files open for a few
        // milliseconds after `gone` appears, so wait until the folder
        // can really be deleted.
        await until(() {
          try {
            folder.deleteSync(recursive: true);
            folder.createSync(); // the group's tearDown deletes it
            return true;
          } on FileSystemException {
            return false;
          }
        });
      });

      final printed = await run('start /b helper.bat\r\necho done');

      expect(printed, contains('done'));
      // It did start, so it was still holding the output then.
      await until(started.existsSync);
    });

    test('gives each line as it is printed', () async {
      final go = File('${folder.path}\\go');
      final script = File('${folder.path}\\s.bat')
        ..writeAsStringSync(
          '@echo off\r\n'
          'echo {"title": "One"}\r\n'
          ':wait\r\n'
          'if exist "${go.path}" goto end\r\n'
          'ping -n 2 127.0.0.1 >nul\r\n'
          'goto wait\r\n'
          ':end\r\n'
          'echo {"title": "Two"}\r\n',
        );
      final told = <String>[];
      final printed = runner.run(
        script.path,
        const [],
        query: 'x',
        timeout: const Duration(seconds: 30),
        onLines: (printed) {
          told.add(printed);
          return true;
        },
      );
      // The script waits for go, so One arrives while it still runs.
      await until(() => told.isNotEmpty);
      expect(told.single.trim(), '{"title": "One"}');
      go.writeAsStringSync('');

      expect(
        [for (final item in parseScriptOutput(await printed)) item.title],
        ['One', 'Two'],
      );
      expect(told.last.trim().split(RegExp(r'\r?\n')), hasLength(2));
    });

    test('that runs too long is ended and told apart', () async {
      final script = File('${folder.path}\\s.bat')
        ..writeAsStringSync('@echo off\r\nping -n 60 127.0.0.1 >nul\r\n');

      await expectLater(
        runner.run(
          script.path,
          const [],
          query: '',
          timeout: const Duration(seconds: 3),
        ),
        // Told apart from other failures, so rows printed are kept.
        throwsA(
          isA<ScriptTimedOut>().having(
            (failure) => failure.message,
            'message',
            'It was still running after 3 seconds.',
          ),
        ),
      );
    });

    /// Runs a script that starts `helper.bat`, which adds to `ticks`
    /// about once a second until told to stop, stops the script once the
    /// helper is going, and expects the helper to have been ended too.
    ///
    /// [script] writes the script into the folder it is given and gives
    /// the program and arguments it is run by. Ending only the script's
    /// own process would leave the helper going.
    Future<void> expectStoppedWithHelper(
      (String, List<String>) Function(String helper) script,
    ) async {
      final started = File('${folder.path}\\started');
      final ticks = File('${folder.path}\\ticks');
      final stop = File('${folder.path}\\stop');
      final helper = File('${folder.path}\\helper.bat')
        ..writeAsStringSync(
          '@echo off\r\n'
          'echo.>"${started.path}"\r\n'
          ':wait\r\n'
          'if exist "${stop.path}" goto :eof\r\n'
          'echo.>>"${ticks.path}"\r\n'
          'ping -n 2 127.0.0.1 >nul\r\n'
          'goto wait\r\n',
        );
      addTearDown(() async {
        stop.writeAsStringSync('');
        await until(() {
          try {
            folder.deleteSync(recursive: true);
            folder.createSync(); // the group's tearDown deletes it
            return true;
          } on FileSystemException {
            return false;
          }
        });
      });
      final (program, arguments) = script(helper.path);
      // Ended once the helper is going, however long a busy PC takes to
      // start it; running too long ends it the same way.
      final end = Completer<void>();
      final ran = runner.run(
        program,
        arguments,
        query: '',
        timeout: const Duration(seconds: 60),
        stop: end.future,
      );
      await until(started.existsSync);
      end.complete();

      await expectLater(
        ran,
        throwsA(
          isA<ScriptFailure>().having(
            (failure) => failure.message,
            'message',
            'Stopped.',
          ),
        ),
      );
      // Ended before the failure is told, so a tick under way has long
      // finished by then; then long enough for two more.
      // No file at all when it was ended before its first tick.
      int ticked() => ticks.existsSync() ? ticks.lengthSync() : 0;
      await Future<void>.delayed(const Duration(seconds: 2));
      final then = ticked();
      await Future<void>.delayed(const Duration(seconds: 3));

      expect(ticked(), then);
    }

    test('that is stopped is ended with what it started', () async {
      await expectStoppedWithHelper((helper) {
        final script = File('${folder.path}\\s.bat')
          ..writeAsStringSync(
            '@echo off\r\nstart /b helper.bat\r\nping -n 60 127.0.0.1 >nul\r\n',
          );
        return (script.path, const []);
      });
    });

    test('that is stopped is ended with what was started by a program that '
        'ends along with it', () async {
      // The script starts a middle program that starts the helper, and
      // puts the middle one in a job that ends it as the script ends, as
      // `py.exe` does with the Python it starts. Gone before it can be
      // looked for, it no longer links the helper to the script, unless
      // the whole tree was found before any of it was ended.
      try {
        await Process.run('python', const ['--version']);
      } on ProcessException {
        markTestSkipped('python not installed');
        return;
      }
      await expectStoppedWithHelper((helper) {
        File('${folder.path}\\middle.py').writeAsStringSync(
          'import subprocess, sys, time\n'
          'subprocess.Popen(["cmd", "/c", sys.argv[1]], '
          'stdin=subprocess.DEVNULL)\n'
          'time.sleep(60)\n',
        );
        final script = File('${folder.path}\\s.py')
          ..writeAsStringSync(
            'import ctypes, subprocess, sys, time\n'
            'from ctypes import wintypes as w\n'
            'k = ctypes.WinDLL("kernel32")\n'
            'k.CreateJobObjectW.restype = w.HANDLE\n'
            'k.SetInformationJobObject.argtypes = '
            '[w.HANDLE, ctypes.c_int, ctypes.c_void_p, w.DWORD]\n'
            'k.AssignProcessToJobObject.argtypes = [w.HANDLE, w.HANDLE]\n'
            'class Limits(ctypes.Structure):\n'
            '    _fields_ = [("times", ctypes.c_int64 * 2), '
            '("flags", w.DWORD), ("sets", ctypes.c_size_t * 2), '
            '("most", w.DWORD), ("affinity", ctypes.c_size_t), '
            '("classes", w.DWORD * 2), ("io", ctypes.c_uint64 * 6), '
            '("memory", ctypes.c_size_t * 4)]\n'
            'job = k.CreateJobObjectW(None, None)\n'
            '# Ended when the script is; what is started from it is not.\n'
            'limits = Limits(flags=0x2000 | 0x1000)\n'
            'assert k.SetInformationJobObject('
            'job, 9, ctypes.byref(limits), ctypes.sizeof(limits))\n'
            'middle = subprocess.Popen([sys.executable, "middle.py", '
            'sys.argv[1]], stdin=subprocess.DEVNULL, '
            'stdout=subprocess.DEVNULL)\n'
            'assert k.AssignProcessToJobObject(job, int(middle._handle))\n'
            'time.sleep(60)\n',
          );
        return ('python', [script.path, helper]);
      });
    });

    test('that fails gives its status and what it said', () async {
      expect(
        () => run('echo went wrong 1>&2\r\nexit /b 3'),
        throwsA(
          isA<ScriptFailure>().having(
            (failure) => failure.message,
            'message',
            'Status 3: went wrong',
          ),
        ),
      );
    });

    test('that is not there cannot be started', () async {
      expect(
        () => runner.run(
          '${folder.path}\\missing.exe',
          const [],
          query: '',
          timeout: const Duration(seconds: 10),
        ),
        throwsA(isA<ScriptFailure>()),
      );
    });
  }, skip: !Platform.isWindows);
}
