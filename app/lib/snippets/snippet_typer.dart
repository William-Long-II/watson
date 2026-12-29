import 'dart:async';

import 'package:flutter/foundation.dart';

import '../platform/platform.dart';
import 'snippet.dart';
import 'typed_snippets.dart';

/// Puts a snippet in place of its keyword as it is typed in any app,
/// while the user has that turned on. The keyboard is watched only
/// then, and only while some snippet has a keyword to watch for.
class SnippetTyper {
  SnippetTyper({
    required this._watch,
    required this._now,
    required this._clipboard,
  });

  final KeyWatch _watch;
  final DateTime Function() _now;
  final Future<String?> Function() _clipboard;

  TypedSnippets _matcher = TypedSnippets(prefix: '', snippets: const []);
  StreamSubscription<TypedKey>? _keys;
  bool _watching = false;
  bool _disposed = false;

  /// Whether the keyboard could not be watched when that was last asked
  /// for, so Settings can say so.
  final failed = ValueNotifier<bool>(false);

  /// Takes the user's settings; called with each change to them.
  void update({
    required bool on,
    required String prefix,
    required List<Snippet> snippets,
  }) {
    _matcher = TypedSnippets(prefix: prefix, snippets: snippets);
    final watching = on && _matcher.watching;
    if (watching == _watching) return;
    _watching = watching;
    if (watching) {
      _keys ??= _watch.keys.listen(_onKey);
    } else {
      unawaited(_keys?.cancel());
      _keys = null;
    }
    unawaited(_turn(watching));
  }

  Future<void> _turn(bool on) async {
    final started = await _watch.watch(on);
    // Only the latest ask counts.
    if (!_disposed && on == _watching) failed.value = on && !started;
  }

  void _onKey(TypedKey key) {
    switch (key) {
      case KeyTyped(:final text, :final number):
        final match = _matcher.type(text);
        if (match != null) unawaited(_replace(match, number));
      case KeyBack():
        _matcher.back();
      case KeysReset():
        _matcher.reset();
    }
  }

  Future<void> _replace(TypedMatch match, int number) async {
    final template = match.snippet.text;
    final text = expandSnippet(
      template,
      now: _now(),
      clipboard: snippetUsesClipboard(template) ? await _readClipboard() : null,
    );
    if (!_watching) return;
    await _watch.replace(
      after: number,
      erase: match.erase,
      text: '$text${match.after}',
    );
  }

  /// What is on the clipboard; nothing when it cannot be read, as in
  /// the bar.
  Future<String?> _readClipboard() async {
    try {
      return await _clipboard();
    } on Exception {
      return null;
    }
  }

  void dispose() {
    unawaited(_keys?.cancel());
    _keys = null;
    if (_watching) unawaited(_watch.watch(false));
    _watching = false;
    _disposed = true;
    failed.dispose();
  }
}
