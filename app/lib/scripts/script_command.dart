import 'dart:convert';
import 'dart:io';

import '../search/result.dart';

/// A script of the user's own, run with what is typed after its
/// keyword; what it prints becomes the list.
class ScriptCommand {
  const ScriptCommand({
    required this.name,
    required this.keyword,
    required this.script,
    this.interpreter = '',
  });

  /// What the bar and Settings call it.
  final String name;

  /// What is typed, with a space, to run it. Lower case, no spaces.
  final String keyword;

  /// The whole path of the script.
  final String script;

  /// The program that runs it, with any arguments, such as
  /// `py -3`. Empty means choose by the script's extension.
  final String interpreter;

  /// What is wrong with this command, in words for the user; null when
  /// it can be used. [others] are the commands it must not clash with
  /// and [reserved] the keywords that already mean something. [exists],
  /// when given, checks the script is there.
  String? problem(
    Iterable<ScriptCommand> others, {
    Set<String> reserved = const {},
    bool Function(String path)? exists,
  }) {
    if (keyword.isEmpty) return 'Give it a keyword to run it by.';
    if (keyword.contains(RegExp(r'\s'))) {
      return 'A keyword cannot contain a space.';
    }
    if (name.isEmpty) return 'Give it a name.';
    if (script.isEmpty) return 'Give it the path of a script.';
    if (reserved.contains(keyword)) {
      return '“$keyword” already means something in the bar.';
    }
    if (others.any((other) => other.keyword == keyword)) {
      return '“$keyword” is already the keyword for another script.';
    }
    if (exists != null && !exists(script)) {
      return 'There is no file at $script.';
    }
    return null;
  }

  /// The program to start and what to pass it, before the query.
  ({String program, List<String> arguments}) get invocation =>
      invocationFor(script, interpreter);

  Map<String, Object> toJson() => {
    'name': name,
    'keyword': keyword,
    'script': script,
    if (interpreter.isNotEmpty) 'interpreter': interpreter,
  };

  /// Null when [json] is not a command this version can use.
  static ScriptCommand? fromJson(Object? json) {
    if (json is! Map) return null;
    final name = json['name'];
    final keyword = json['keyword'];
    final script = json['script'];
    final interpreter = json['interpreter'];
    if (name is! String || keyword is! String || script is! String) {
      return null;
    }
    final command = ScriptCommand(
      name: name,
      keyword: keyword,
      script: script,
      interpreter: interpreter is String ? interpreter : '',
    );
    return command.problem(const []) == null ? command : null;
  }

  @override
  bool operator ==(Object other) =>
      other is ScriptCommand &&
      other.name == name &&
      other.keyword == keyword &&
      other.script == script &&
      other.interpreter == interpreter;

  @override
  int get hashCode => Object.hash(name, keyword, script, interpreter);
}

/// How [script] is started: by [interpreter] when one is given, else by
/// the program its extension suggests, else as a program itself.
({String program, List<String> arguments}) invocationFor(
  String script,
  String interpreter,
) {
  final given = interpreter.trim().split(RegExp(r'\s+'));
  if (given.first.isNotEmpty) {
    return (program: given.first, arguments: [...given.skip(1), script]);
  }
  final dot = script.lastIndexOf('.');
  final extension = dot < 0 ? '' : script.substring(dot + 1).toLowerCase();
  return switch (extension) {
    // A Mac has no plain `python`.
    'py' || 'pyw' => (
      program: Platform.isWindows ? 'python' : 'python3',
      arguments: [script],
    ),
    'js' || 'mjs' || 'cjs' => (program: 'node', arguments: [script]),
    'rb' => (program: 'ruby', arguments: [script]),
    'sh' => (program: 'sh', arguments: [script]),
    'ps1' => (
      program: 'powershell',
      arguments: [
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy',
        'Bypass',
        '-File',
        script,
      ],
    ),
    _ => (program: script, arguments: const []),
  };
}

/// One row a script asked for.
class ScriptItem {
  const ScriptItem({
    required this.title,
    required this.action,
    this.id,
    this.subtitle,
    this.more = const [],
  });

  final String title;
  final String? subtitle;

  /// The script's own name for the row, if it gave one.
  final String? id;

  /// What Enter does.
  final ResultAction action;

  /// What else the row offers, in its action list after [action].
  final List<ResultAction> more;
}

/// Why a script's rows cannot be shown, in words for whoever wrote it.
class ScriptFailure implements Exception {
  const ScriptFailure(this.message);
  final String message;

  @override
  String toString() => message;
}

/// The newest form of output understood.
const scriptOutputVersion = 2;

/// The most rows taken from one run.
const scriptItemLimit = 50;

/// Reads what a script printed: `{"version": 2, "items": [...]}`, or
/// the list of items alone. Version 1 is read the same way: version 2
/// only added `actions`. Nothing printed is no rows. [home] stands
/// in for `~` at the start of a path.
///
/// Throws [ScriptFailure] when it cannot be read. Fields not known are
/// passed over, so a script written for a later Watson still runs.
List<ScriptItem> parseScriptOutput(String printed, {String home = ''}) {
  final text = printed.trim();
  if (text.isEmpty) return const [];
  final Object? json;
  try {
    json = jsonDecode(text);
  } on FormatException catch (error) {
    throw ScriptFailure(
      'What it printed is not JSON (${error.message}). '
      'Expected {"items": [{"title": "…"}]}.',
    );
  }
  final Object? items;
  if (json is List) {
    items = json;
  } else if (json is Map) {
    final version = json['version'];
    if (version is num && version > scriptOutputVersion) {
      throw ScriptFailure(
        'Its output is version $version; this Watson reads up to '
        '$scriptOutputVersion.',
      );
    }
    items = json['items'] ?? const <Object?>[];
  } else {
    items = null;
  }
  if (items is! List) {
    throw const ScriptFailure(
      'Expected {"items": [{"title": "…"}]}, or the list alone.',
    );
  }
  return [
    for (final (index, item) in items.take(scriptItemLimit).indexed)
      _item(item, index + 1, home),
  ];
}

ScriptItem _item(Object? json, int number, String home) {
  if (json is! Map) throw ScriptFailure('Item $number is not an object.');
  final title = json['title'];
  if (title is! String || title.trim().isEmpty) {
    throw ScriptFailure('Item $number has no title.');
  }
  final id = json['id'];
  final subtitle = json['subtitle'];
  final actions = _actions(json['actions'], number, home);
  return ScriptItem(
    title: title,
    subtitle: subtitle is String && subtitle.isNotEmpty ? subtitle : null,
    id: switch (id) {
      String() => id,
      num() => '$id',
      _ => null,
    },
    // A script may give both, so that a Watson from before `actions`
    // still has something for Enter; `actions` is the newer word. That
    // Watson refuses version 2 output, so it reaches `action` only when
    // the output says version 1, gives none or is a bare list.
    action:
        actions.firstOrNull ??
        (json['action'] == null
            ? CopyText(title)
            : _action(json['action'], 'Item $number', home)),
    more: actions.skip(1).toList(),
  );
}

/// The actions an item lists; none when it gives no list, or an empty
/// one.
List<ResultAction> _actions(Object? json, int number, String home) {
  if (json == null) return const [];
  if (json is! List) {
    throw ScriptFailure('Item $number: actions is not a list.');
  }
  return [
    for (final (index, action) in json.indexed)
      _action(action, 'Item $number, action ${index + 1}', home),
  ];
}

/// [where] names the action in what is said when it is wrong.
ResultAction _action(Object? json, String where, String home) {
  if (json is! Map) {
    throw ScriptFailure('$where: action is not an object.');
  }
  String field(String name) {
    final value = json[name];
    if (value is String && value.isNotEmpty) return value;
    throw ScriptFailure('$where: ${json['type']} needs "$name".');
  }

  // What the action list calls it, when the script names it.
  final given = json['label'];
  String label(String usual) =>
      given is String && given.trim().isNotEmpty ? given.trim() : usual;

  switch (json['type']) {
    case 'open_url':
      final url = field('url').trim();
      final lower = url.toLowerCase();
      if (!['http://', 'https://', 'mailto:'].any(lower.startsWith)) {
        throw ScriptFailure(
          '$where: open_url takes an http, https or mailto address, '
          'not "$url".',
        );
      }
      return OpenUrl(url, label: label('Open'));
    case 'copy_clipboard':
      return CopyText(field('content'), label: label('Copy'));
    case 'open_file':
      final path = field('path').trim();
      final tilde =
          path == '~' || path.startsWith('~/') || path.startsWith(r'~\');
      return OpenPath(
        tilde && home.isNotEmpty ? '$home${path.substring(1)}' : path,
        label: label('Open'),
      );
    case final type:
      throw ScriptFailure(
        '$where: "$type" is not an action. Use open_url, '
        'copy_clipboard or open_file.',
      );
  }
}
