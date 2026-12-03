import '../clipboard/clipboard_history.dart';
import '../files/files_source.dart';
import '../notes/notes_source.dart';
import '../search/fuzzy.dart';
import '../search/result.dart';
import '../search/source.dart';
import '../snippets/snippets_source.dart';
import '../switcher/windows_source.dart';

/// Things Watson itself can do, found by name like an app: "settings",
/// "clipboard history", "snippets", "quit".
class CommandsSource implements SearchSource {
  CommandsSource({
    required this.clipboardHistory,
    this.openWindows = false,
    this.files = false,
  });

  /// Whether the clipboard history is being kept, and so worth offering.
  final bool clipboardHistory;

  /// Whether open windows, and files, are being found.
  final bool openWindows;
  final bool files;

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
          subtitle: 'Or type ${ClipboardSource.keyword}',
          action: const ShowQuery('${ClipboardSource.keyword} '),
        ),
      if (openWindows)
        (
          id: 'windows',
          title: 'Switch Window',
          subtitle: 'Or type ${WindowsSource.keyword} and a space',
          action: const ShowQuery('${WindowsSource.keyword} '),
        ),
      if (files)
        (
          id: 'files',
          title: 'Find Files',
          subtitle: 'Or type ${FilesSource.keyword} and a space',
          action: const ShowQuery('${FilesSource.keyword} '),
        ),
      (
        id: 'note',
        title: 'New Note',
        subtitle: 'Or type ${NotesSource.keyword} and a space',
        action: const ShowQuery('${NotesSource.keyword} '),
      ),
      (
        id: 'snippets',
        title: 'Snippets',
        subtitle: 'Or type ${SnippetsSource.keyword}',
        action: const ShowQuery('${SnippetsSource.keyword} '),
      ),
      (
        id: 'settings',
        title: 'Watson Settings',
        subtitle: 'Ctrl+,',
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
      final match = fuzzyMatch(typed, command.title.toLowerCase());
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
        ),
      );
    }
    return results;
  }
}
