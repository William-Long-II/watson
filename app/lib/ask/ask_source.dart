import 'dart:async';
import 'dart:io';

import '../search/result.dart';
import '../search/shorten.dart';
import '../search/source.dart';
import 'asker.dart';

/// Asks an AI what is typed after its keyword, once Enter says to:
/// nothing is sent while the user types. The answer comes into the bar
/// as it is written, and goes when other words are typed or the bar
/// closes, which also ends the request.
class AskSource implements SearchSource {
  AskSource(this._asker);

  final Asker _asker;

  String keyword = 'ai';
  AiService service = AiService.anthropic;
  String model = AiService.anthropic.standardModel;

  /// The user's key for [service]; while there is none, nothing is
  /// offered.
  String? key;

  /// Above everything but a sum, as a script's rows are.
  static const listScore = 12000;

  _Asked? _asked;
  StreamSubscription<AskPart>? _answering;

  /// Completes what [enter] gave for the question being answered.
  Completer<void>? _ended;

  /// Whether a question is on its way or being answered.
  bool get asking => _answering != null;

  @override
  Future<void> refresh() async {}

  /// Ends the request, if one is going, and forgets its answer.
  void cancel() {
    unawaited(_answering?.cancel());
    _answering = null;
    _asked = null;
    final ended = _ended;
    _ended = null;
    if (ended != null && !ended.isCompleted) ended.complete();
  }

  @override
  List<SearchResult> search(String query) {
    final typed = query.trimLeft();
    final key = this.key;
    if (key == null || !typed.toLowerCase().startsWith('$keyword ')) {
      cancel();
      return const [];
    }
    final words = typed.substring(keyword.length).trim();
    final asked = _asked;
    if (asked != null &&
        (asked.words != words ||
            asked.service != service ||
            asked.model != model ||
            asked.key != key)) {
      cancel();
    }
    if (words.isEmpty) {
      return [
        _row(
          id: 'ask:empty',
          title: 'Ask ${service.assistant}',
          subtitle: 'Type a question after “$keyword ”',
          action: const NoAction(),
        ),
      ];
    }
    return switch (_asked) {
      null => [
        _row(
          id: 'ask:offer',
          title: 'Ask ${service.assistant}',
          subtitle: 'Enter sends “$words” to ${service.company}',
          action: AskAi(words),
        ),
      ],
      final asked => _answer(asked),
    };
  }

  List<SearchResult> _answer(_Asked asked) {
    final name = service.assistant;
    final text = asked.answer;
    return [
      if (text.isEmpty && asked.state == _State.going)
        _row(
          id: 'ask:asking',
          title: 'Asking $name…',
          action: const NoAction(),
        ),
      if (text.isNotEmpty)
        _row(
          id: 'ask:answer',
          title: _firstLine(text),
          subtitle: switch (asked) {
            _Asked(state: _State.going) => '$name is answering…',
            _Asked(cutShort: true) => 'Cut short · $name · $mainHint shows all',
            _ => '$name · $mainHint shows all',
          },
          // Not pasted half written.
          action: asked.state == _State.going
              ? const NoAction()
              : PasteText(text),
          more: asked.state == _State.going
              ? const []
              : [CopyText(text), EditNote(text: '${asked.words}\n\n$text')],
          preview: text,
        ),
      // Under what had come of the answer.
      if (asked.declined)
        _row(
          id: 'ask:declined',
          below: true,
          title: '$name would not answer that',
          action: const NoAction(),
        ),
      if (text.isEmpty &&
          asked.state == _State.ended &&
          !asked.declined &&
          asked.failure == null)
        _row(
          id: 'ask:none',
          title: asked.cutShort
              ? '$name reached the limit before answering'
              : '$name gave no answer',
          action: AskAi(asked.words, again: true),
        ),
      if (asked.failure case final failure?)
        _row(
          id: 'ask:failed',
          below: true,
          title: failure.message,
          action: failure.inSettings
              ? const RunCommand(BarCommand.askSettings)
              : AskAi(asked.words, again: true),
        ),
    ];
  }

  /// The keys that show the preview pane, as the hints name them.
  static final mainHint = Platform.isMacOS ? 'Cmd+P' : 'Ctrl+P';

  static String _firstLine(String text) {
    final line = text
        .split('\n')
        .map((line) => line.trim())
        .firstWhere((line) => line.isNotEmpty, orElse: () => text);
    return shorten(line, 200);
  }

  SearchResult _row({
    required String id,
    required String title,
    String? subtitle,
    required ResultAction action,
    List<ResultAction> more = const [],
    String? preview,
    bool below = false,
  }) => SearchResult(
    id: id,
    title: title,
    subtitle: subtitle,
    kind: ResultKind.ask,
    action: action,
    score: below ? listScore - 1 : listScore,
    preview: preview,
    more: more,
    remembered: false,
    exclusive: true,
  );

  /// Sends [words], as Enter on the offer asks. [onMore] is called as
  /// each piece of the answer comes, and when it ends, while its words
  /// are the ones typed.
  Future<void> enter(String words, {void Function()? onMore}) {
    cancel();
    final key = this.key;
    if (key == null) return Future.value();
    final asked = _asked = _Asked(words, service, model, key);
    final ended = _ended = Completer<void>();
    void show() {
      if (identical(_asked, asked)) onMore?.call();
    }

    void end() {
      if (identical(_asked, asked)) _answering = null;
      if (!ended.isCompleted) ended.complete();
      show();
    }

    _answering = _asker
        .ask(service, key: key, model: model, words: words)
        .listen(
          (part) {
            switch (part) {
              case AskText(:final text):
                asked.text.write(text);
              case AskEnd(:final cutShort, :final declined):
                asked
                  ..state = _State.ended
                  ..cutShort = cutShort
                  ..declined = declined;
            }
            show();
          },
          onError: (Object error) {
            asked
              ..state = _State.ended
              ..failure = error is AskFailure
                  ? error
                  : AskFailure('${service.company} could not be asked.');
          },
          onDone: () {
            asked.state = _State.ended;
            end();
          },
          cancelOnError: false,
        );
    return ended.future;
  }
}

enum _State { going, ended }

/// One question, and what has come of it.
class _Asked {
  _Asked(this.words, this.service, this.model, this.key);
  final String words;
  final AiService service;
  final String model;
  final String key;

  final text = StringBuffer();

  /// What has come of the answer, with half an emoji made `�`: it is
  /// cleaned whole, since an emoji's halves may come in different pieces.
  String get answer => wellFormed(text.toString()).trim();
  var state = _State.going;
  var cutShort = false;
  var declined = false;
  AskFailure? failure;
}
