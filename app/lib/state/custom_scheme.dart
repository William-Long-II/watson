/// Colours of the user's own: five chosen, the rest worked out from
/// them where they are drawn. Each is 0xRRGGBB.
class CustomScheme {
  const CustomScheme({
    required this.id,
    required this.name,
    required this.background,
    required this.text,
    required this.border,
    required this.selected,
    required this.accent,
  });

  /// What `settings.json` records as the scheme in use. Starts with
  /// [idPrefix], which no scheme Watson comes with does.
  final String id;
  final String name;

  final int background;
  final int text;

  /// Dividers and outlines.
  final int border;

  /// The highlighted row.
  final int selected;

  /// The cursor and the letters that matched.
  final int accent;

  static const idPrefix = 'custom-';

  /// An id none of [others] has.
  static String newId(Iterable<CustomScheme> others) {
    final taken = {for (final other in others) other.id};
    var n = 1;
    while (taken.contains('$idPrefix$n')) {
      n++;
    }
    return '$idPrefix$n';
  }

  CustomScheme copyWith({
    String? name,
    int? background,
    int? text,
    int? border,
    int? selected,
    int? accent,
  }) => CustomScheme(
    id: id,
    name: name ?? this.name,
    background: background ?? this.background,
    text: text ?? this.text,
    border: border ?? this.border,
    selected: selected ?? this.selected,
    accent: accent ?? this.accent,
  );

  Map<String, Object> toJson() => {
    'id': id,
    'name': name,
    'background': hex(background),
    'text': hex(text),
    'border': hex(border),
    'selected': hex(selected),
    'accent': hex(accent),
  };

  /// Null when anything is missing or is not a colour.
  static CustomScheme? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final name = json['name'];
    if (id is! String || !id.startsWith(idPrefix) || name is! String) {
      return null;
    }
    int? colour(String key) {
      final value = json[key];
      return value is String ? parseHex(value) : null;
    }

    final background = colour('background');
    final text = colour('text');
    final border = colour('border');
    final selected = colour('selected');
    final accent = colour('accent');
    if (background == null ||
        text == null ||
        border == null ||
        selected == null ||
        accent == null) {
      return null;
    }
    return CustomScheme(
      id: id,
      name: name,
      background: background,
      text: text,
      border: border,
      selected: selected,
      accent: accent,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CustomScheme &&
      other.id == id &&
      other.name == name &&
      other.background == background &&
      other.text == text &&
      other.border == border &&
      other.selected == selected &&
      other.accent == accent;

  @override
  int get hashCode =>
      Object.hash(id, name, background, text, border, selected, accent);
}

final _six = RegExp(r'^#?([0-9a-fA-F]{6})$');
final _three = RegExp(r'^#?([0-9a-fA-F]{3})$');

/// The colour written as `#RRGGBB`, `RRGGBB` or `#RGB`, as 0xRRGGBB;
/// null for anything else.
int? parseHex(String text) {
  final typed = text.trim();
  if (_six.firstMatch(typed) case final match?) {
    return int.parse(match[1]!, radix: 16);
  }
  if (_three.firstMatch(typed) case final match?) {
    final short = match[1]!;
    return int.parse(
      [for (final c in short.split('')) '$c$c'].join(),
      radix: 16,
    );
  }
  return null;
}

/// [rgb] as `#RRGGBB`.
String hex(int rgb) =>
    '#${(rgb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
