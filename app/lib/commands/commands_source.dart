import '../platform/platform.dart';
import '../search/fuzzy.dart';
import '../search/keywords.dart';
import '../search/result.dart';
import '../search/source.dart';
import '../ui/words.dart';
import '../update/release.dart';

/// Things Watson itself can do, found by name like an app: "settings",
/// "clipboard history", "scenes", "quit"; and what the computer can,
/// such as "lock", "mute", "volume 40" or a sound output's name.
class CommandsSource implements SearchSource {
  CommandsSource({
    required this.clipboardHistory,
    this.openWindows = false,
    this.files = false,
    this.browserHistory = false,
    this.keywords = const Keywords(),
    this.update,
    this.screens = _unknown,
    this.outputs = _none,
  });

  static int _unknown() => 0;
  static List<SoundOutput> _none() => const [];

  /// Where sound can be played, as last asked.
  final List<SoundOutput> Function() outputs;

  /// How far Up and Down move the volume or brightness.
  static const step = 10;

  /// A level's name, or the start of it, and a number: "vol 40",
  /// "brightness 70%".
  static final _levelTo = RegExp(r'^([a-z]+) +(\d{1,3}) *%?$');

  /// Taken off a match score, so an app named as well comes first:
  /// "left" may be Left 4 Dead, "speakers" an app.
  static const _behindApps = 50;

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

  /// Whether the first word of [typed] begins a word of [title]. A
  /// bracket or dash ends a word too: "realtek" is in "Speakers
  /// (Realtek)".
  /// Both are divided alike, at anything not a letter or digit, so
  /// "wh-1000" begins "WH" in "Headphones (WH-1000XM4)".
  static bool _startsAWord(String typed, String title) {
    final first = typed
        .split(_notInAWord)
        .firstWhere((part) => part.isNotEmpty, orElse: () => '');
    if (first.isEmpty) return false;
    return title.split(_notInAWord).any((word) => word.startsWith(first));
  }

  static final _notInAWord = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

  /// The newer Watson that can be installed, if one was found.
  final Version? update;

  /// Whether the clipboard history is being kept, and so worth offering.
  final bool clipboardHistory;

  /// Whether open windows, and files, are being found.
  final bool openWindows;
  final bool files;

  /// Whether browser history is being read.
  final bool browserHistory;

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
      if (browserHistory)
        (
          id: 'history',
          title: 'Browser History',
          subtitle: 'Or type ${keywords[Keyword.history]} and a space',
          action: ShowQuery('${keywords[Keyword.history]} '),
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
      for (final level in Level.values)
        for (final (way, by) in [('Up', step), ('Down', -step)])
          (
            id: '${level.name}$way',
            title: '${level.title} $way',
            subtitle: 'Or type ${level.title.toLowerCase()} and a number',
            action: SetLevel(level, by: by),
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
    final results = <SearchResult>[?_levelRow(typed), ..._outputRows(typed)];
    for (final command in commands) {
      final title = command.title.toLowerCase();
      // What the computer itself does is found only by letters typed
      // together, from a word's start: "cb" is not "Empty Recycle Bin",
      // nor "right" Brightness.
      if ((command.action is RunSystemCommand || command.action is SetLevel) &&
          !(title.contains(typed) && _startsAWord(typed, title))) {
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
          score: command.action is ChangeWindow
              ? match.score - _behindApps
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

  /// The row that sets a level to the number typed after its name.
  static SearchResult? _levelRow(String typed) {
    final asked = _levelTo.firstMatch(typed);
    if (asked == null) return null;
    final word = asked[1]!;
    final percent = int.parse(asked[2]!);
    if (percent > 100) return null;
    for (final level in Level.values) {
      final name = level.title.toLowerCase();
      // Three letters at least: "b 40" is not brightness.
      if (word.length < 3 || !name.startsWith(word)) continue;
      return SearchResult(
        id: 'command:${level.name}To',
        title: '${level.title} $percent%',
        kind: ResultKind.command,
        action: SetLevel(level, to: percent),
        score: fuzzyMatch(word, name)!.score,
        // What was typed, not a thing to come back to.
        remembered: false,
      );
    }
    return null;
  }

  /// Each sound output that [typed] names, or all of them for "sound"
  /// or "output".
  List<SearchResult> _outputRows(String typed) => [
    for (final output in outputs())
      if (_named(typed, output.name) case final match?)
        SearchResult(
          id: 'command:output:${output.id}',
          title: output.name,
          subtitle: output.inUse ? 'Sound output, in use' : 'Sound output',
          kind: ResultKind.command,
          action: UseSoundOutput(output.id),
          score: match.score - _behindApps,
          highlights: match.positions,
        ),
  ];

  /// How [typed] matches an output called [name]: by the start of a
  /// word of its name, after "sound" or "output" or not. Those words,
  /// or three letters of them, match every output.
  static FuzzyMatch? _named(String typed, String name) {
    const lead = 'sound output';
    if (typed.length >= 3 &&
        (lead.startsWith(typed) || 'output'.startsWith(typed))) {
      return FuzzyMatch(fuzzyMatch(typed, lead)!.score, const []);
    }
    var wanted = typed;
    for (final word in ['$lead ', 'sound ', 'output ']) {
      if (typed.startsWith(word)) {
        wanted = typed.substring(word.length).trim();
        break;
      }
    }
    final lower = name.toLowerCase();
    if (!_startsAWord(wanted, lower)) return null;
    return fuzzyMatch(wanted, lower);
  }
}
