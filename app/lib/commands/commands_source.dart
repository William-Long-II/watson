import '../platform/platform.dart';
import '../search/fuzzy.dart';
import '../search/keywords.dart';
import '../search/result.dart';
import '../search/source.dart';
import '../ui/words.dart';
import '../update/release.dart';

/// Things Watson itself can do, found by name like an app: "settings",
/// "clipboard history", "scenes", "quit".
class CommandsSource implements SearchSource {
  CommandsSource({
    required this.clipboardHistory,
    this.openWindows = false,
    this.files = false,
    this.keywords = const Keywords(),
    this.update,
    this.screens = _unknown,
  });

  static int _unknown() => 0;

  /// How many screens there are, for a window to be moved between; 0
  /// when that is not known.
  final int Function() screens;

  /// Titles as the US spells them, so they are found that way too.
  static const _spelt = {
    'centre': 'center window',
    'maximise': 'maximize window',
  };

  /// [typed] matched against [other], with no letters to mark in the
  /// title as shown.
  static FuzzyMatch? _asSpelt(String typed, String? other) {
    final match = other == null ? null : fuzzyMatch(typed, other);
    return match == null ? null : FuzzyMatch(match.score, const []);
  }

  /// Whether the first word of [typed] begins a word of [title].
  static bool _startsAWord(String typed, String title) {
    final first = typed.split(' ').first;
    return title.split(' ').any((word) => word.startsWith(first));
  }

  /// The newer Watson that can be installed, if one was found.
  final Version? update;

  /// Whether the clipboard history is being kept, and so worth offering.
  final bool clipboardHistory;

  /// Whether open windows, and files, are being found.
  final bool openWindows;
  final bool files;

  /// What each list is opened by, to say so beside its command.
  final Keywords keywords;

  @override
  Future<void> refresh() async {}

  @override
  List<SearchResult> search(String query) {
    final typed = query.trim().toLowerCase();
    // Not listed before the user types: that list is for apps.
    if (typed.isEmpty) return const [];

    final commands = [
      if (clipboardHistory)
        (
          id: 'clipboard',
          title: 'Clipboard History',
          subtitle: 'Or type ${keywords[Keyword.clipboard]}',
          action: ShowQuery('${keywords[Keyword.clipboard]} '),
        ),
      if (openWindows)
        (
          id: 'windows',
          title: 'Switch Window',
          subtitle: 'Or type ${keywords[Keyword.windows]} and a space',
          action: ShowQuery('${keywords[Keyword.windows]} '),
        ),
      if (files)
        (
          id: 'files',
          title: 'Find Files',
          subtitle: 'Or type ${keywords[Keyword.files]} and a space',
          action: ShowQuery('${keywords[Keyword.files]} '),
        ),
      (
        id: 'note',
        title: 'New Note',
        subtitle: 'Or type ${keywords[Keyword.notes]} and a space',
        action: ShowQuery('${keywords[Keyword.notes]} '),
      ),
      (
        id: 'snippets',
        title: 'Snippets',
        subtitle: 'Or type ${keywords[Keyword.snippets]}',
        action: ShowQuery('${keywords[Keyword.snippets]} '),
      ),
      (
        id: 'scenes',
        title: 'Scenes',
        subtitle: 'Or type ${keywords[Keyword.scenes]} and a space',
        action: ShowQuery('${keywords[Keyword.scenes]} '),
      ),
      if (update case final version?)
        (
          id: 'update',
          title: 'Update Watson',
          subtitle: 'Version $version is ready to install',
          action: const RunCommand(BarCommand.update),
        ),
      for (final (change, title) in [
        (WindowChange.leftHalf, 'Left Half'),
        (WindowChange.rightHalf, 'Right Half'),
        (WindowChange.maximise, 'Maximise Window'),
        (WindowChange.centre, 'Centre Window'),
        if (screens() != 1) (WindowChange.nextScreen, 'Next Screen'),
      ])
        (
          id: change.name,
          title: title,
          subtitle: 'The window the bar was opened over',
          action: ChangeWindow(null, change),
        ),
      for (final command in SystemCommand.values)
        (
          id: command.name,
          title: command.title,
          subtitle: command.asksFirst ? 'Asks first' : null,
          action: RunSystemCommand(command),
        ),
      (
        id: 'reindex',
        title: 'Reindex Apps and Files',
        subtitle: 'Looks again for what is new',
        action: const RunCommand(BarCommand.reindex),
      ),
      (
        id: 'settings',
        title: 'Watson Settings',
        subtitle: '$mainKey+,',
        action: const RunCommand(BarCommand.settings),
      ),
      (
        id: 'quit',
        title: 'Quit Watson',
        subtitle: null,
        action: const RunCommand(BarCommand.quit),
      ),
    ];
    final results = <SearchResult>[];
    for (final command in commands) {
      final title = command.title.toLowerCase();
      // What the computer itself does is found only by letters typed
      // together: "cb" is not "Empty Recycle Bin".
      if (command.action is RunSystemCommand && !title.contains(typed)) {
        continue;
      }
      // A window's place is named from a word's start: "gh" is not in
      // "Right Half" as a person means it.
      if (command.action is ChangeWindow &&
          !_startsAWord(typed, title) &&
          !_startsAWord(typed, _spelt[command.id] ?? '')) {
        continue;
      }
      final match =
          fuzzyMatch(typed, title) ?? _asSpelt(typed, _spelt[command.id]);
      if (match == null) continue;
      results.add(
        SearchResult(
          id: 'command:${command.id}',
          title: command.title,
          subtitle: command.subtitle,
          kind: ResultKind.command,
          action: command.action,
          // An app named as well comes first: "left" may be Left 4 Dead.
          score: command.action is ChangeWindow
              ? match.score - 50
              : match.score,
          highlights: match.positions,
          // Never under Recent, nor first for a few letters, where a
          // second Enter from habit would restart the computer.
          remembered: switch (command.action) {
            RunSystemCommand(:final command) => !command.asksFirst,
            _ => true,
          },
        ),
      );
    }
    return results;
  }
}
