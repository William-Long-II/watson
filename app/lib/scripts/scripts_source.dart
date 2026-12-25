import 'dart:async';

import '../platform/platform.dart';
import '../search/fuzzy.dart';
import '../search/result.dart';
import '../search/source.dart';
import 'script_command.dart';

/// Shows what the user's scripts print. A script takes time, so
/// [search] answers with what the last run for the same words gave, the
/// items a run printing a line at a time has printed so far, what was
/// last shown for other words, or a row saying it is running; [answer]
/// does the run.
class ScriptsSource implements SearchSource {
  ScriptsSource(
    this._runner, {
    this.home = '',
    this.pause = const Duration(milliseconds: 200),
    this.timeout = const Duration(seconds: 5),
    this.enterTimeout = const Duration(minutes: 1),
  });

  final ScriptRunner _runner;

  /// Stands in for `~` in a path a script gives.
  final String home;

  /// How long typing must rest before a script is run.
  final Duration pause;

  /// How long a script may take.
  final Duration timeout;

  /// How long a script run by Enter may take.
  final Duration enterTimeout;

  /// The scripts, in the order Settings lists them.
  List<ScriptCommand> commands = const [];

  /// Above everything but a sum, in the script's own order.
  static const listScore = 12000;

  /// Under an app that matches as well, as other things of the user's
  /// own are.
  static const _weakest = 3000;

  final _answers = <_Asked, List<SearchResult>>{};
  _Asked? _wanted;
  Completer<void>? _running;

  /// What [_running] is a run for.
  _Asked? _asking;

  /// The rows [_asking] has printed so far, a line at a time.
  List<SearchResult>? _partial;

  /// What [search] last showed for a script that runs as you type, so
  /// that while its run for other words starts those rows stay rather
  /// than flash away.
  (ScriptCommand, List<SearchResult>)? _lastShown;

  /// The run Enter last started, and what it gave once it has ended.
  _Asked? _entered;
  List<SearchResult>? _enteredAnswer;

  /// Runs Enter started that have not ended, even those no longer
  /// shown: the same words typed again show the run going on, rather
  /// than offer to start a second.
  final _going = <_Asked>{};

  /// The rows each of [_going] has printed so far, a line at a time.
  final _goingRows = <_Asked, List<SearchResult>>{};

  /// The paths [newIconPaths] has already given.
  final _iconsGiven = <String>{};

  /// Whether the last [search] wanted a run that has not been made.
  bool get waiting => _wanted != null;

  /// Ends a run nobody is waiting for any longer.
  void stop() {
    _running?.complete();
    _running = null;
    _asking = null;
    _partial = null;
  }

  /// Forgets every answer, so a list is asked for afresh.
  void forget() {
    _answers.clear();
    _lastShown = null;
  }

  /// The files whose OS icon a row shows, now or once typed, that this
  /// has not given before: each is read once, even one the OS has no
  /// icon for.
  List<String> newIconPaths() {
    final paths = {
      for (final command in commands)
        if (_defaultIcon(command) case ScriptFileIcon(:final path)) path,
      for (final rows in [..._answers.values, ?_enteredAnswer, ?_partial])
        for (final row in rows) ?row.iconPath,
    };
    return [
      for (final path in paths)
        if (_iconsGiven.add(path)) path,
    ];
  }

  ScriptIcon? _defaultIcon(ScriptCommand command) =>
      scriptIcon(command.icon, home: home, folder: command.folder);

  @override
  Future<void> refresh() async {}

  @override
  List<SearchResult> search(String query) {
    _wanted = null;
    final typed = query.trimLeft();
    final lower = typed.toLowerCase();
    for (final command in commands) {
      if (!lower.startsWith('${command.keyword} ')) continue;
      final asked = _Asked(
        command,
        typed.substring(command.keyword.length).trim(),
      );
      _keepEntered(asked);
      if (command.onEnter) {
        _lastShown = null;
        return _toEnter(asked);
      }
      if (_answers[asked] case final answer?) return _show(command, answer);
      _wanted = asked;
      if (asked == _asking && _partial != null) {
        return _show(command, _partial!);
      }
      if (_lastShown case (final shown, final rows) when shown == command) {
        return [for (final row in rows) _kept(row)];
      }
      return [_runningRow(command)];
    }

    _keepEntered(null);
    _lastShown = null;
    final words = lower.trim();
    if (words.isEmpty) return const [];
    final results = <SearchResult>[];
    for (final command in commands) {
      final match = fuzzyMatch(words, command.name.toLowerCase());
      final exact = command.keyword == words;
      if (!exact && (match == null || match.score < _weakest)) continue;
      final icon = _shown(_defaultIcon(command));
      results.add(
        SearchResult(
          id: 'script:${command.keyword}',
          title: command.name,
          subtitle: 'Type ${command.keyword} and a space',
          kind: ResultKind.script,
          action: ShowQuery('${command.keyword} '),
          score: exact ? listScore : match!.score - 1,
          highlights: exact ? const [] : match!.positions,
          iconPath: icon.file,
          picturePath: icon.picture,
          emoji: icon.emoji,
        ),
      );
    }
    return results;
  }

  /// [row], given for the words typed before, kept on screen while the
  /// run for the words typed now has none: it says so, and does nothing,
  /// as what it would do is for those other words.
  SearchResult _kept(SearchResult row) => SearchResult(
    id: '$keptRowPrefix${row.id}',
    title: row.title,
    subtitle: 'Waiting for the new words…',
    kind: row.kind,
    action: const NoAction(),
    score: row.score,
    iconPath: row.iconPath,
    picturePath: row.picturePath,
    emoji: row.emoji,
    preview: row.preview,
    remembered: false,
    exclusive: true,
  );

  List<SearchResult> _show(ScriptCommand command, List<SearchResult> rows) {
    _lastShown = (command, rows);
    return rows;
  }

  /// Lets go of the run Enter started unless [asked] is what it was
  /// started for: it is shown only while its words stay typed, so the
  /// same words typed again offer to run it again. The run itself goes
  /// on.
  void _keepEntered(_Asked? asked) {
    if (asked == _entered) return;
    _entered = null;
    _enteredAnswer = null;
  }

  /// The row for a script that runs on Enter: one that offers to run
  /// it, one saying it is running, or what its run gave.
  List<SearchResult> _toEnter(_Asked asked) {
    final command = asked.command;
    if (asked == _entered) {
      return _enteredAnswer ?? [_runningRow(command)];
    }
    if (_going.lookup(asked) case final going?) {
      // Shown again: its end is shown as if it had never been let go.
      _entered = going;
      _enteredAnswer = _goingRows[going];
      return _enteredAnswer ?? [_runningRow(command)];
    }
    final icon = _shown(_defaultIcon(command));
    return [
      SearchResult(
        id: 'script:${command.keyword}:run',
        title: 'Run ${command.name}',
        subtitle: asked.words.isEmpty
            ? 'Enter runs it'
            : 'Enter runs it with “${asked.words}”',
        kind: ResultKind.script,
        action: RunScript(command.keyword, asked.words),
        score: listScore,
        iconPath: icon.file,
        picturePath: icon.picture,
        emoji: icon.emoji,
        remembered: false,
        exclusive: true,
      ),
    ];
  }

  SearchResult _runningRow(ScriptCommand command) => SearchResult(
    id: 'script:${command.keyword}:running',
    title: 'Running ${command.name}…',
    kind: ResultKind.script,
    action: const NoAction(),
    score: listScore,
    remembered: false,
    exclusive: true,
  );

  /// Runs the script command with [keyword] with [words], as Enter on
  /// its row asks. It is not stopped by what is typed next or by the
  /// bar closing, since it may be part way through doing something;
  /// only by [enterTimeout].
  ///
  /// Until it ends, [search] shows it running, even once its words
  /// are typed again after something else. Says how it ended:
  /// [EnterRun.replaced] when what it gave is not to be shown, since
  /// other words are typed or Enter started another run.
  ///
  /// [onMore] is called each time a run printing a line at a time has
  /// printed more items, while they are shown.
  Future<EnterRun> enter(
    String keyword,
    String words, {
    void Function()? onMore,
  }) async {
    final command = commands
        .where((command) => command.keyword == keyword)
        .firstOrNull;
    if (command == null) return EnterRun.replaced;
    final asked = _entered = _Asked(command, words);
    _enteredAnswer = null;
    _going.add(asked);
    final List<SearchResult>? results;
    try {
      results = await _run(
        asked,
        enterTimeout,
        Completer<void>().future,
        onRows: (rows) {
          // Kept while not shown, for its words typed again.
          _goingRows[asked] = rows;
          if (!identical(_entered, asked)) return;
          _enteredAnswer = rows;
          onMore?.call();
        },
      );
    } finally {
      _going.remove(asked);
      _goingRows.remove(asked);
    }
    if (!identical(_entered, asked)) return EnterRun.replaced;
    final done = results == null;
    _enteredAnswer =
        results ??
        [
          SearchResult(
            id: 'script:${command.keyword}:done',
            title: '${command.name} is done',
            kind: ResultKind.script,
            action: const NoAction(),
            score: listScore,
            remembered: false,
            exclusive: true,
          ),
        ];
    return done ? EnterRun.done : EnterRun.listed;
  }

  /// Runs the script the last [search] was waiting for, once typing has
  /// rested. True when there is now an answer for it to show; false
  /// when nothing was wanted, or something else was typed meanwhile.
  ///
  /// A script printing a line at a time has its items shown as they
  /// come: [onMore] is called each time there are more, while the same
  /// words are wanted.
  Future<bool> answer({void Function()? onMore}) async {
    final asked = _wanted;
    if (asked == null) return false;
    // Asked again while the run is on its way: that run will do.
    if (asked == _asking) return false;
    // Whatever was running is for words no longer wanted.
    _running?.complete();
    final stop = _running = Completer<void>();
    _asking = asked;
    _partial = null;
    if (pause > Duration.zero) await Future<void>.delayed(pause);
    if (stop.isCompleted) return false;

    final results =
        await _run(
          asked,
          timeout,
          stop.future,
          onRows: (rows) {
            if (stop.isCompleted) return;
            _partial = rows;
            if (_wanted == asked) onMore?.call();
          },
        ) ??
        [_foundNothing(asked.command)];
    if (stop.isCompleted) return false;
    _running = null;
    _asking = null;
    _partial = null;
    // Enough for going back over what was just typed.
    if (_answers.length >= 20) _answers.remove(_answers.keys.first);
    _answers[asked] = results;
    return _wanted == asked;
  }

  /// Runs [asked] and gives its rows, or a row saying what went wrong;
  /// null when it printed nothing. A script printing a line at a time
  /// has [onRows] given its rows so far each time it prints more, and
  /// keeps them if it is then ended for running too long.
  Future<List<SearchResult>?> _run(
    _Asked asked,
    Duration timeout,
    Future<void> stop, {
    required void Function(List<SearchResult> rows) onRows,
  }) async {
    var given = <ScriptItem>[];
    // What was wrong with a line printed that could not be read: the run
    // says that, as it would had it ended, even if it then runs too long.
    ScriptFailure? broken;
    // False once nothing more printed can change the rows before the
    // end, so a long output is not read over and over for nothing.
    bool more(String printed) {
      // Blank lines so far tell nothing yet: wait for the first that is
      // not, which says whether the rest come a line at a time.
      if (printed.trim().isEmpty) return true;
      // A document, read whole once the run ends.
      if (!scriptPrintsLines(printed)) return false;
      final List<ScriptItem> items;
      try {
        items = parseScriptOutput(
          printed,
          home: home,
          folder: asked.command.folder,
        );
      } on ScriptFailure catch (failure) {
        // Said once the run ends, as whatever is wrong is still there.
        broken = failure;
        return false;
      }
      if (items.length > given.length) {
        given = items;
        onRows(_rows(asked.command, items));
      }
      // Past the most shown, more lines change nothing.
      return given.length < scriptItemLimit;
    }

    try {
      final (:program, :arguments) = asked.command.invocation;
      final printed = await _runner.run(
        program,
        arguments,
        query: asked.words,
        timeout: timeout,
        stop: stop,
        onLines: more,
      );
      final items = parseScriptOutput(
        printed,
        home: home,
        folder: asked.command.folder,
      );
      return items.isEmpty ? null : _rows(asked.command, items);
    } on ScriptTimedOut catch (failure) {
      if (broken != null || given.isEmpty) {
        return [_failed(asked.command, (broken ?? failure).message)];
      }
      // A slow script printing a line at a time is the likeliest to run
      // too long: what it found is kept, and the last row says why
      // there is no more. One fewer than the most shown are kept, so
      // that row has a place in the list.
      final kept = given.take(scriptItemLimit - 1).toList();
      return [
        ..._rows(asked.command, kept),
        _failed(
          asked.command,
          failure.message,
          title: '${asked.command.name} was stopped',
          place: kept.length,
        ),
      ];
    } on ScriptFailure catch (failure) {
      return [_failed(asked.command, failure.message)];
    } on Exception catch (error) {
      // Said, as any other failure is: left unsaid, the row would go
      // on saying the script is running.
      return [_failed(asked.command, 'It could not be run: $error')];
    }
  }

  SearchResult _foundNothing(ScriptCommand command) => SearchResult(
    id: 'script:${command.keyword}:none',
    title: '${command.name} found nothing',
    kind: ResultKind.script,
    action: const NoAction(),
    score: listScore,
    remembered: false,
    exclusive: true,
  );

  List<SearchResult> _rows(ScriptCommand command, List<ScriptItem> items) {
    final standing = _defaultIcon(command);
    return [
      for (final (index, item) in items.indexed)
        if (_shown(item.icon ?? standing) case final icon)
          SearchResult(
            id: 'script:${command.keyword}:${item.id ?? index}',
            title: item.title,
            subtitle: item.subtitle ?? command.name,
            kind: ResultKind.script,
            action: item.action,
            more: item.more,
            score: listScore - index,
            iconPath: icon.file,
            picturePath: icon.picture,
            emoji: icon.emoji,
            preview: item.preview,
            // The script chose the order.
            remembered: false,
            exclusive: true,
          ),
    ];
  }

  /// One row that says what went wrong; Enter copies all of it. It
  /// comes after [place] rows of the script's own.
  SearchResult _failed(
    ScriptCommand command,
    String message, {
    String? title,
    int place = 0,
  }) {
    final first = message.split('\n').first.trim();
    return SearchResult(
      id: 'script:${command.keyword}:error',
      title: title ?? '${command.name} did not work',
      subtitle: first.length <= 200 ? first : '${first.substring(0, 199)}…',
      kind: ResultKind.script,
      action: CopyText(message),
      score: listScore - place,
      remembered: false,
      exclusive: true,
    );
  }
}

/// How the id of a row kept from words typed before starts.
const keptRowPrefix = 'kept:';

/// Where a row finds [icon]: a file the OS gives the icon of, a
/// picture, or a character.
({String? file, String? picture, String? emoji}) _shown(ScriptIcon? icon) =>
    switch (icon) {
      ScriptFileIcon(:final path) => (file: path, picture: null, emoji: null),
      ScriptPicture(:final path) => (file: null, picture: path, emoji: null),
      ScriptEmoji(:final text) => (file: null, picture: null, emoji: text),
      null => (file: null, picture: null, emoji: null),
    };

class _Asked {
  const _Asked(this.command, this.words);
  final ScriptCommand command;
  final String words;

  @override
  bool operator ==(Object other) =>
      other is _Asked && other.command == command && other.words == words;

  @override
  int get hashCode => Object.hash(command, words);
}

/// How a run Enter started ended.
enum EnterRun {
  /// It gave rows to show, or a row saying what went wrong.
  listed,

  /// It printed nothing: it has done what it does.
  done,

  /// Other words were typed, or Enter started another run, before it
  /// ended; what it gave is not shown.
  replaced,
}
