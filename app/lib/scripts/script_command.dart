import 'dart:convert';
import 'dart:io';

import 'package:characters/characters.dart';
import 'package:path/path.dart' as p;

import '../search/result.dart';

/// A script of the user's own, run with what is typed after its
/// keyword; what it prints becomes the list.
class ScriptCommand {
  const ScriptCommand({
    required this.name,
    required this.keyword,
    required this.script,
    this.interpreter = '',
    this.icon = '',
    this.onEnter = false,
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

  /// What its rows show when an item gives no icon of its own, written
  /// as an item's `icon` is; see [scriptIcon]. Empty means the Scripts
  /// icon.
  final String icon;

  /// Whether it runs once, when Enter is pressed, rather than as the
  /// words are typed: for a script that does something rather than
  /// lists something, and so may take longer.
  final bool onEnter;

  /// The folder [script] is in, which an icon's relative path starts
  /// from.
  String get folder {
    final cut = script.lastIndexOf(RegExp(r'[\\/]'));
    return cut < 0 ? '' : script.substring(0, cut);
  }

  /// What is wrong with this command, in words for the user; null when
  /// it can be used. [others] are the commands it must not clash with
  /// and [reserved] the keywords that already mean something. [exists],
  /// when given, checks the script is there, and [found] that the file
  /// or folder its icon names is there. [home] stands in for `~`.
  String? problem(
    Iterable<ScriptCommand> others, {
    Set<String> reserved = const {},
    bool Function(String path)? exists,
    bool Function(String path)? found,
    String home = '',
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
    final path = switch (scriptIcon(icon, home: home, folder: folder)) {
      ScriptPicture(:final path) || ScriptFileIcon(:final path) => path,
      _ => null,
    };
    if (path != null && found != null && !found(path)) {
      return 'There is no file at $path for its icon.';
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
    if (icon.isNotEmpty) 'icon': icon,
    if (onEnter) 'onEnter': true,
  };

  /// Null when [json] is not a command this version can use.
  static ScriptCommand? fromJson(Object? json) {
    if (json is! Map) return null;
    final name = json['name'];
    final keyword = json['keyword'];
    final script = json['script'];
    final interpreter = json['interpreter'];
    final icon = json['icon'];
    final onEnter = json['onEnter'];
    if (name is! String || keyword is! String || script is! String) {
      return null;
    }
    final command = ScriptCommand(
      name: name,
      keyword: keyword,
      script: script,
      interpreter: interpreter is String ? interpreter : '',
      icon: icon is String ? icon : '',
      onEnter: onEnter == true,
    );
    return command.problem(const []) == null ? command : null;
  }

  @override
  bool operator ==(Object other) =>
      other is ScriptCommand &&
      other.name == name &&
      other.keyword == keyword &&
      other.script == script &&
      other.interpreter == interpreter &&
      other.icon == icon &&
      other.onEnter == onEnter;

  @override
  int get hashCode =>
      Object.hash(name, keyword, script, interpreter, icon, onEnter);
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
    this.icon,
    this.preview,
    this.more = const [],
  });

  final String title;
  final String? subtitle;

  /// Text for the preview pane, if the item gave any.
  final String? preview;

  /// What the row shows in place of an icon, if the item gave one.
  final ScriptIcon? icon;

  /// The script's own name for the row, if it gave one.
  final String? id;

  /// What Enter does.
  final ResultAction action;

  /// What else the row offers, in its action list after [action].
  final List<ResultAction> more;
}

/// What a script's row shows in place of the Scripts icon.
sealed class ScriptIcon {
  const ScriptIcon();
}

/// An image file, drawn small.
final class ScriptPicture extends ScriptIcon {
  const ScriptPicture(this.path);
  final String path;

  @override
  bool operator ==(Object other) =>
      other is ScriptPicture && other.path == path;

  @override
  int get hashCode => path.hashCode;
}

/// A file, folder or app, shown by the icon the OS gives it.
final class ScriptFileIcon extends ScriptIcon {
  const ScriptFileIcon(this.path);
  final String path;

  @override
  bool operator ==(Object other) =>
      other is ScriptFileIcon && other.path == path;

  @override
  int get hashCode => path.hashCode;
}

/// One character, such as an emoji.
final class ScriptEmoji extends ScriptIcon {
  const ScriptEmoji(this.text);
  final String text;

  @override
  bool operator ==(Object other) => other is ScriptEmoji && other.text == text;

  @override
  int get hashCode => text.hashCode;
}

/// Reads an `icon` as a script or Settings gives it: one character,
/// such as an emoji, is shown as it is; a path ending in a
/// [pictureExtensions] is that picture; any other path is the
/// file whose icon the OS shows. A path may start with `~`, which
/// [home] stands in for, and one that is not whole starts from
/// [folder]. Empty is no icon.
ScriptIcon? scriptIcon(String text, {String home = '', String folder = ''}) {
  final given = text.trim();
  if (given.isEmpty) return null;
  if (given.characters.length == 1) return ScriptEmoji(given);
  final path = _wholePath(given, home, folder);
  final dot = path.lastIndexOf('.');
  final extension = dot < 0 ? '' : path.substring(dot + 1).toLowerCase();
  return pictureExtensions.contains(extension)
      ? ScriptPicture(path)
      : ScriptFileIcon(path);
}

/// [path] with [home] for a `~` it starts with.
String _withHome(String path, String home) {
  final tilde = path == '~' || path.startsWith('~/') || path.startsWith(r'~\');
  return tilde && home.isNotEmpty ? '$home${path.substring(1)}' : path;
}

/// [path] made whole and in the system's own form: separators all
/// one way and `.` and `..` steps gone, as Windows asks for an icon.
String _wholePath(String path, String home, String folder) {
  if (path.startsWith('~')) return _normal(_withHome(path, home));
  final whole =
      path.startsWith('/') ||
      path.startsWith(r'\') ||
      RegExp(r'^[A-Za-z]:[\\/]').hasMatch(path);
  if (whole || folder.isEmpty) return _normal(path);
  return _normal('$folder${Platform.pathSeparator}$path');
}

/// [path] with its `.` and `..` steps gone. On Windows every `/`
/// becomes `\` first, since [p.normalize] takes only `\\` as the
/// start of a network path, and `//server/share` would lose a slash.
String _normal(String path) =>
    p.normalize(Platform.isWindows ? path.replaceAll('/', r'\') : path);

/// Why a script's rows cannot be shown, in words for whoever wrote it.
class ScriptFailure implements Exception {
  const ScriptFailure(this.message);
  final String message;

  @override
  String toString() => message;
}

/// A script ended for still running after [after].
class ScriptTimedOut extends ScriptFailure {
  ScriptTimedOut(this.after)
    : super('It was still running after ${after.inSeconds} seconds.');
  final Duration after;
}

/// The newest form of output understood.
const scriptOutputVersion = 2;

/// The most rows taken from one run.
const scriptItemLimit = 50;

/// Reads what a script printed: `{"version": 2, "items": [...]}`, the
/// list of items alone, or one item per line, each line an object with
/// a `title`, as a script prints them while it is still finding more.
/// Version 1 is read the same way: version 2 only added `actions`.
/// Nothing printed is no rows. [home] stands in for `~` at the start of
/// a path, and an icon's path that is not whole starts from [folder],
/// the script's own.
///
/// Throws [ScriptFailure] when it cannot be read. Fields not known are
/// passed over, so a script written for a later Watson still runs.
List<ScriptItem> parseScriptOutput(
  String printed, {
  String home = '',
  String folder = '',
}) {
  final text = printed.trim();
  if (text.isEmpty) return const [];
  if (_lineItems(text) case final lines?) {
    return [
      for (final (index, line) in lines.take(scriptItemLimit).indexed)
        _item(_lineJson(line, index + 1), index + 1, home, folder),
    ];
  }
  final Object? json;
  try {
    json = _decode(text);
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
      _item(item, index + 1, home, folder),
  ];
}

/// Whether what a script printed is one item per line: true when its
/// first line is an item, an object with a `title` and no `items`, on
/// its own.
bool scriptPrintsLines(String printed) => _lineItems(printed.trim()) != null;

/// The lines of [text] that are not blank, when its first is an item on
/// its own; otherwise null, as for a document set out over many lines.
List<String>? _lineItems(String text) {
  final lines = [
    for (final line in const LineSplitter().convert(text))
      if (line.trim().isNotEmpty) line,
  ];
  if (lines.isEmpty || !lines.first.trimLeft().startsWith('{')) return null;
  try {
    final first = jsonDecode(lines.first);
    // A whole document on one line may have a title of its own, as
    // fields Watson does not know are passed over; its items say what
    // it is.
    if (first is Map &&
        first.containsKey('title') &&
        !first.containsKey('items')) {
      return lines;
    }
  } on FormatException {
    return null;
  }
  return null;
}

/// [text] read as JSON, with half an emoji in any string (a script that
/// cut its text in the middle of one, as JavaScript's `slice` can) made
/// `�`, since Flutter cannot draw text that is not well-formed UTF-16.
Object? _decode(String text) => jsonDecode(
  text,
  reviver: (_, value) =>
      value is String ? utf8.decode(utf8.encode(value)) : value,
);

Object? _lineJson(String line, int number) {
  try {
    return _decode(line);
  } on FormatException catch (error) {
    throw ScriptFailure(
      'Line $number is not JSON (${error.message}). Printing a line at a '
      'time, each line is one item, such as {"title": "…"}.',
    );
  }
}

ScriptItem _item(Object? json, int number, String home, String folder) {
  if (json is! Map) throw ScriptFailure('Item $number is not an object.');
  final title = json['title'];
  if (title is! String || title.trim().isEmpty) {
    throw ScriptFailure('Item $number has no title.');
  }
  final id = json['id'];
  final subtitle = json['subtitle'];
  final icon = json['icon'];
  if (icon != null && icon is! String) {
    throw ScriptFailure('Item $number: icon is not a string.');
  }
  final preview = json['preview'];
  if (preview != null && preview is! String) {
    throw ScriptFailure('Item $number: preview is not a string.');
  }
  final actions = _actions(json['actions'], number, home);
  return ScriptItem(
    title: title,
    subtitle: subtitle is String && subtitle.isNotEmpty ? subtitle : null,
    preview: preview is String && preview.trim().isNotEmpty ? preview : null,
    id: switch (id) {
      String() => id,
      num() => '$id',
      _ => null,
    },
    icon: icon is String ? scriptIcon(icon, home: home, folder: folder) : null,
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
      return OpenPath(
        _withHome(field('path').trim(), home),
        label: label('Open'),
      );
    case final type:
      throw ScriptFailure(
        '$where: "$type" is not an action. Use open_url, '
        'copy_clipboard or open_file.',
      );
  }
}
