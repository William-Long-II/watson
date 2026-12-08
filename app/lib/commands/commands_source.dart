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
  });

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
      final match = fuzzyMatch(typed, title);
      if (match == null) continue;
      results.add(
        SearchResult(
          id: 'command:${command.id}',
          title: command.title,
          subtitle: command.subtitle,
          kind: ResultKind.command,
          action: command.action,
          score: match.score,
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
