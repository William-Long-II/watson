/// A piece of text kept to paste again: a signature, an address, a
/// reply written many times.
class Snippet {
  const Snippet({required this.name, required this.text, this.keyword = ''});

  /// What it is found by in the bar.
  final String name;

  /// Optional short word that brings it straight to the top, such as
  /// `sig`. Lower case, no spaces.
  final String keyword;

  /// What is pasted, after [expandSnippet] fills in any variables.
  final String text;

  /// What is wrong with this snippet, in words for the user; null when
  /// it can be used. [others] are the snippets it must not clash with,
  /// and [reserved] the keywords the bar gives another meaning.
  String? problem(Iterable<Snippet> others, {Set<String> reserved = const {}}) {
    if (name.isEmpty) return 'Give it a name to find it by.';
    if (text.trim().isEmpty) return 'Give it some text to paste.';
    if (keyword.contains(RegExp(r'\s'))) {
      return 'A keyword cannot contain a space.';
    }
    if (reserved.contains(keyword)) {
      return '“$keyword” already means something in the bar.';
    }
    final lower = name.toLowerCase();
    if (others.any((other) => other.name.toLowerCase() == lower)) {
      return 'Another snippet is already called “$name”.';
    }
    if (keyword.isNotEmpty && others.any((other) => other.keyword == keyword)) {
      return '“$keyword” is already the keyword for another snippet.';
    }
    return null;
  }

  Map<String, Object> toJson() => {
    'name': name,
    'keyword': keyword,
    'text': text,
  };

  /// Null when [json] is not a snippet this version can use.
  static Snippet? fromJson(Object? json) {
    if (json is! Map) return null;
    final name = json['name'];
    final keyword = json['keyword'];
    final text = json['text'];
    if (name is! String || text is! String) return null;
    final snippet = Snippet(
      name: name,
      text: text,
      keyword: keyword is String ? keyword : '',
    );
    return snippet.problem(const []) == null ? snippet : null;
  }

  @override
  bool operator ==(Object other) =>
      other is Snippet &&
      other.name == name &&
      other.keyword == keyword &&
      other.text == text;

  @override
  int get hashCode => Object.hash(name, keyword, text);
}

/// [template] with its variables filled in:
///
/// - `{date}` and `{time}`: [now], as `2026-03-07` and `09:05`
/// - `{date:FORMAT}` and `{time:FORMAT}`: [now] in a `strftime` format,
///   such as `{date:%d/%m/%Y}`; see [_formatTime] for what is understood
/// - `{clipboard}`: [clipboard], or nothing when there is none
/// - `{input:NAME}`: what the user typed for NAME in [inputs], or
///   nothing when it is not there; see [snippetInputs]
///
/// Anything else in braces is left as it is, so code and JSON paste
/// unchanged.
String expandSnippet(
  String template, {
  required DateTime now,
  String? clipboard,
  Map<String, String> inputs = const {},
}) {
  final out = StringBuffer();
  _walk(
    template,
    text: out.write,
    variable: (inner) => _variable(inner, now, clipboard, inputs),
  );
  return out.toString();
}

/// Whether [template] needs the clipboard read before it is expanded.
bool snippetUsesClipboard(String template) => template.contains('{clipboard}');

/// The names [template] asks for with `{input:NAME}`, each once, in the
/// order they first appear: what the bar asks the user before pasting.
List<String> snippetInputs(String template) {
  final names = <String>[];
  _walk(
    template,
    text: (_) {},
    variable: (inner) {
      final name = _inputName(inner);
      if (name == null) return null;
      if (!names.contains(name)) names.add(name);
      return '';
    },
  );
  return names;
}

/// Goes through [template] in order, handing plain [text] on as it is
/// and each `{inner}` to [variable]: what that gives is put in its
/// place, and when it gives null the braces are passed on as text.
void _walk(
  String template, {
  required void Function(String) text,
  required String? Function(String inner) variable,
}) {
  var rest = template;
  while (true) {
    final open = rest.indexOf('{');
    final close = open < 0 ? -1 : rest.indexOf('}', open);
    if (close < 0) break;
    final inner = rest.substring(open + 1, close);
    // In `{ {date}` the variable starts at the second brace.
    final nested = inner.lastIndexOf('{');
    if (nested >= 0) {
      text(rest.substring(0, open + 1 + nested));
      rest = rest.substring(open + 1 + nested);
      continue;
    }
    text(rest.substring(0, open));
    text(variable(inner) ?? rest.substring(open, close + 1));
    rest = rest.substring(close + 1);
  }
  text(rest);
}

/// The name in `{input:NAME}` written as `{inner}`, trimmed, or null
/// when it is not one: `{input:}` names nothing.
String? _inputName(String inner) {
  if (!inner.startsWith('input:')) return null;
  final name = inner.substring('input:'.length).trim();
  return name.isEmpty ? null : name;
}

/// What the variable written as `{inner}` stands for, or null when it
/// is not one.
String? _variable(
  String inner,
  DateTime now,
  String? clipboard,
  Map<String, String> inputs,
) {
  if (_inputName(inner) case final name?) return inputs[name] ?? '';
  final colon = inner.indexOf(':');
  final name = colon < 0 ? inner : inner.substring(0, colon);
  final format = colon < 0 ? null : inner.substring(colon + 1);
  return switch (name) {
    'clipboard' when format == null => clipboard ?? '',
    'date' => _formatTime(now, format ?? '%Y-%m-%d'),
    'time' => _formatTime(now, format ?? '%H:%M'),
    _ => null,
  };
}

const _days = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', //
  'Sunday',
];
const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', //
  'August', 'September', 'October', 'November', 'December',
];

/// [at] in a `strftime` [format], or null when the format is empty or
/// uses something not understood here. Understood: `%Y %y %m %d %e %H
/// %I %M %S %p %A %a %B %b %%`, and a `-` after the `%` to drop the
/// leading zero, as in `%-d`.
String? _formatTime(DateTime at, String format) {
  if (format.isEmpty) return null;
  final out = StringBuffer();
  for (var i = 0; i < format.length; i++) {
    if (format[i] != '%') {
      out.write(format[i]);
      continue;
    }
    if (++i >= format.length) return null;
    final bare = format[i] == '-';
    if (bare && ++i >= format.length) return null;
    String two(int value) => bare ? '$value' : '$value'.padLeft(2, '0');
    final hour12 = at.hour % 12 == 0 ? 12 : at.hour % 12;
    final String? piece = switch (format[i]) {
      'Y' => '${at.year}',
      'y' => two(at.year % 100),
      'm' => two(at.month),
      'd' => two(at.day),
      'e' => bare ? '${at.day}' : '${at.day}'.padLeft(2),
      'H' => two(at.hour),
      'I' => two(hour12),
      'M' => two(at.minute),
      'S' => two(at.second),
      'p' => at.hour < 12 ? 'AM' : 'PM',
      'A' => _days[at.weekday - 1],
      'a' => _days[at.weekday - 1].substring(0, 3),
      'B' => _months[at.month - 1],
      'b' => _months[at.month - 1].substring(0, 3),
      '%' => '%',
      _ => null,
    };
    if (piece == null) return null;
    out.write(piece);
  }
  return out.toString();
}
