import 'snippet.dart';

/// What is typed before a keyword unless the user picks another.
const defaultSnippetPrefix = ';';

/// What is wrong with [prefix] as the one typed before a keyword, in
/// words for the user; null when it can be used. It is kept short and
/// free of letters and digits, so ordinary words never start a snippet.
String? snippetPrefixProblem(String prefix) {
  final length = prefix.runes.length;
  if (length == 0) return 'Give it a character to type first, such as ;';
  if (length > 3) return 'Keep it to three characters at most.';
  if (prefix.contains(RegExp(r'\s'))) return 'It cannot contain a space.';
  if (prefix.contains(RegExp(r'[\p{L}\p{N}]', unicode: true))) {
    return 'Use a mark such as ; or // rather than letters or digits.';
  }
  return null;
}

/// Whether [snippet] can be put in place of its keyword as it is typed
/// in another app: it needs a keyword, and must not ask for anything,
/// as there is no bar there to ask in.
bool typesItself(Snippet snippet) =>
    snippet.keyword.isNotEmpty && snippetInputs(snippet.text).isEmpty;

/// A keyword typed after its prefix, to be replaced by its snippet.
class TypedMatch {
  const TypedMatch(this.snippet, {required this.erase, this.after = ''});

  final Snippet snippet;

  /// How many characters to take back: the prefix, the keyword and
  /// [after].
  final int erase;

  /// What was typed after the keyword, to be typed again after the
  /// snippet. Empty unless another keyword starts with this one, when
  /// the snippet waits for the next character to tell them apart.
  final String after;
}

/// Watches what is typed for a snippet's keyword after [prefix], such
/// as `;sig`, one character at a time.
///
/// Only the last few characters are kept: never more than the longest
/// prefix and keyword, and none after [reset]. Nothing is kept anywhere
/// else, so what is typed is not stored.
class TypedSnippets {
  TypedSnippets({required String prefix, required Iterable<Snippet> snippets})
    : _triggers = {
        for (final snippet in snippets)
          if (typesItself(snippet)) '$prefix${snippet.keyword}': snippet,
      } {
    _longest = _triggers.keys.fold(0, (most, trigger) {
      final length = trigger.runes.length;
      return length > most ? length : most;
    });
  }

  /// Each prefix and keyword, and the snippet it brings.
  final Map<String, Snippet> _triggers;
  late final int _longest;

  /// The characters typed lately, one entry each, at most [_longest].
  final _typed = <String>[];

  /// A keyword typed in full that another keyword starts with: what
  /// comes next decides between them.
  String? _waiting;

  /// Whether there is any keyword to watch for; with none, nothing need
  /// be passed on at all.
  bool get watching => _triggers.isNotEmpty;

  /// How many characters are kept now. For tests: what is typed is
  /// never kept beyond this.
  int get kept => _typed.length;

  /// Takes [character], as typed, and gives the keyword it finishes, if
  /// any. Each call is one key, which one Backspace takes back.
  TypedMatch? type(String character) {
    if (!watching || character.isEmpty) return null;
    _typed.add(character);
    if (_typed.length > _longest) _typed.removeAt(0);

    if (_waiting case final waiting?) {
      _waiting = null;
      final goingOn = '$waiting$character';
      if (!_triggers.keys.any((trigger) => trigger.startsWith(goingOn))) {
        final match = TypedMatch(
          _triggers[waiting]!,
          erase: waiting.runes.length + 1,
          after: character,
        );
        reset();
        // It is typed again after the snippet, so may start the next
        // keyword.
        _typed.add(character);
        return match;
      }
    }

    final typed = _typed.join();
    String? found;
    for (final trigger in _triggers.keys) {
      if (typed.endsWith(trigger) &&
          (found == null || trigger.length > found.length)) {
        found = trigger;
      }
    }
    if (found == null) return null;
    if (_triggers.keys.any((t) => t != found && t.startsWith(found!))) {
      _waiting = found;
      return null;
    }
    final match = TypedMatch(_triggers[found]!, erase: found.runes.length);
    reset();
    return match;
  }

  /// Backspace: the last character typed is gone.
  void back() {
    if (_typed.isNotEmpty) _typed.removeLast();
    _waiting = null;
  }

  /// Forgets everything typed: the caret moved, the user went to
  /// another field or app, or pressed a shortcut.
  void reset() {
    _typed.clear();
    _waiting = null;
  }
}
