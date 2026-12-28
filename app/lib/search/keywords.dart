/// The lists the bar opens on a keyword of Watson's own, with the
/// keyword each starts out with.
enum Keyword {
  clipboard('cb', 'Clipboard history', 'What was copied'),
  snippets('sn', 'Snippets', 'The text kept to paste'),
  scenes('sc', 'Scenes', 'The sets of things opened together'),
  windows('w', 'Open windows', 'Windows and browser tabs to switch to'),
  files('f', 'Files', 'Files and folders alone'),
  history('h', 'Browser history', 'Pages visited in your browsers'),
  notes('n', 'Notes', 'A new note, and the ones written'),
  ask('ai', 'Ask an AI', 'A question for the AI you chose, once it is on');

  const Keyword(this.standard, this.label, this.lists);

  /// The keyword until the user chooses another.
  final String standard;
  final String label;

  /// What typing the keyword shows, for Settings.
  final String lists;
}

/// The keyword each of Watson's lists answers to: its own, unless the
/// user changed it to free the letters for something else.
class Keywords {
  const Keywords([this._changed = const {}]);

  final Map<Keyword, String> _changed;

  String operator [](Keyword keyword) => _changed[keyword] ?? keyword.standard;

  /// Every keyword in use, in the order of [Keyword.values].
  Set<String> get all => {for (final keyword in Keyword.values) this[keyword]};

  bool get isStandard => _changed.isEmpty;

  /// These, but with [keyword] answering to [value].
  Keywords change(Keyword keyword, String value) => Keywords({
    for (final MapEntry(:key, value: other) in _changed.entries)
      if (key != keyword) key: other,
    if (value != keyword.standard) keyword: value,
  });

  static final _space = RegExp(r'\s');

  /// What is wrong with [value] as the keyword for [keyword], or null.
  /// [taken] is the keywords of web searches and snippets, each with
  /// what it belongs to, as in `{'g': 'the web search Google'}`.
  String? problem(
    Keyword keyword,
    String value, {
    Map<String, String> taken = const {},
  }) {
    if (value.isEmpty) return 'A keyword needs at least one letter.';
    if (value.contains(_space)) return 'A keyword cannot contain a space.';
    if (value != value.toLowerCase()) return 'Use small letters.';
    for (final other in Keyword.values) {
      if (other != keyword && this[other] == value) {
        return '“$value” already lists ${other.label.toLowerCase()}.';
      }
    }
    if (taken[value] case final owner?) {
      return '“$value” is already the keyword for $owner.';
    }
    return null;
  }

  /// Only what differs from the keywords Watson came with.
  Map<String, String> toJson() => {
    for (final MapEntry(:key, :value) in _changed.entries) key.name: value,
  };

  /// Anything not understood, or that would give two lists one
  /// keyword, keeps Watson's own.
  ///
  /// Browser history and Ask an AI came later than the rest, so what
  /// the user had before wins: a list they moved to its keyword, or one
  /// in [taken] (their web searches, snippets and the like). Each of
  /// these then starts on the first of its [later] keywords that is
  /// free.
  factory Keywords.fromJson(Object? json, {Set<String> taken = const {}}) {
    final saved = json is Map ? json : const {};
    // Out of the way while the older lists take what they chose.
    var keywords = Keywords({
      for (final (index, keyword) in later.keys.indexed)
        keyword: ' ' * (index + 1),
    });
    for (final keyword in Keyword.values) {
      final value = saved[keyword.name];
      if (value is! String) continue;
      final changed = keywords.change(keyword, value);
      if (keywords.problem(keyword, value) == null) keywords = changed;
    }
    for (final MapEntry(key: keyword, value: choices) in later.entries) {
      if (!keywords[keyword].startsWith(' ')) continue;
      final inUse = {...keywords.all, ...taken};
      keywords = keywords.change(
        keyword,
        choices.firstWhere(
          (value) => !inUse.contains(value),
          orElse: () => choices.last,
        ),
      );
    }
    return keywords;
  }

  /// The lists that came later, with the keywords each starts on, the
  /// first that is free.
  static const later = {
    Keyword.history: ['h', 'hi', 'hist', 'history'],
    Keyword.ask: ['ai', 'ask', 'askai'],
  };

  @override
  bool operator ==(Object other) =>
      other is Keywords &&
      Keyword.values.every((keyword) => other[keyword] == this[keyword]);

  @override
  int get hashCode =>
      Object.hashAll([for (final keyword in Keyword.values) this[keyword]]);
}
