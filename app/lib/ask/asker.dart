import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../search/shorten.dart';

/// The AI services a question can be sent to, each with the user's own
/// key.
enum AiService {
  anthropic(
    company: 'Anthropic',
    assistant: 'Claude',
    standardModel: 'claude-haiku-5-5',
    keyPage: 'https://platform.claude.com/settings/keys',
  ),
  openai(
    company: 'OpenAI',
    assistant: 'ChatGPT',
    standardModel: 'gpt-6-luna',
    keyPage: 'https://platform.openai.com/api-keys',
  ),
  gemini(
    company: 'Google',
    assistant: 'Gemini',
    standardModel: 'gemini-3.5-flash-lite',
    keyPage: 'https://aistudio.google.com/apikey',
  );

  const AiService({
    required this.company,
    required this.assistant,
    required this.standardModel,
    required this.keyPage,
  });

  /// Who answers for the service: who refuses a key, or is busy.
  final String company;

  /// What the bar calls the one being asked.
  final String assistant;

  /// The model asked until the user names another: the service's own
  /// small, quick one.
  final String standardModel;

  /// Where a key for it is made.
  final String keyPage;

  /// What the service's key is kept under in the OS's key store.
  String get keyName => 'ai-$name';

  /// Whether [text] holds a key: Anthropic's and OpenAI's begin `sk-`
  /// (`sk-ant-`, `sk-proj-` and the like), Google's `AIza` or, for newer
  /// ones, `AQ.`. A key may follow other text, such as a model already in
  /// the field, a quote or `Bearer `, so the shapes are looked for
  /// anywhere, not only at the start. No model's name holds one (a
  /// fine-tuned name like `ft:gpt-6-luna:my-org:task-sorter:abc123` has
  /// `sk-` only before a short word), so text like this in the Model field
  /// is a key pasted in the wrong place, and is never kept, synced or
  /// written out as a model. Case matters, as it does in keys.
  static bool looksLikeKey(String text) => _key.hasMatch(text.trim());

  static final _key = RegExp(
    r'^sk-|sk-(ant|proj|svcacct|admin)-|sk-[A-Za-z0-9]{20}|AIza|AQ\.',
  );

  /// Where questions go, but for [base] in tests.
  Uri endpoint(String model, {Uri? base}) {
    final root = base ?? Uri.parse(_hosts[this]!);
    return switch (this) {
      anthropic => root.resolve('/v1/messages'),
      openai => root.resolve('/v1/chat/completions'),
      gemini =>
        root
            .resolve(
              '/v1beta/models/${Uri.encodeComponent(model)}'
              ':streamGenerateContent',
            )
            .replace(queryParameters: {'alt': 'sse'}),
    };
  }

  static const _hosts = {
    anthropic: 'https://api.anthropic.com',
    openai: 'https://api.openai.com',
    gemini: 'https://generativelanguage.googleapis.com',
  };
}

/// What each answer is asked to be. Short, so it fits the bar, and plain,
/// since the bar shows text as it is.
const askInstruction =
    'Answer briefly, in plain text without Markdown. The answer is shown '
    'in a small window and may be pasted into another app.';

/// How long an answer may be, in tokens. Any thinking the model does
/// counts towards it too.
const askLimit = 2048;

/// A piece of an answer as it comes.
sealed class AskPart {
  const AskPart();
}

/// More of the answer's text.
final class AskText extends AskPart {
  const AskText(this.text);
  final String text;
}

/// The answer has ended: [cutShort] when it reached [askLimit], and
/// [declined] when the service would not answer.
final class AskEnd extends AskPart {
  const AskEnd({this.cutShort = false, this.declined = false});
  final bool cutShort;
  final bool declined;
}

/// Why a question got no answer, in words for the user.
class AskFailure implements Exception {
  const AskFailure(this.message, {this.inSettings = false});
  final String message;

  /// Whether it is fixed in Settings: the key or the model.
  final bool inSettings;

  @override
  String toString() => message;
}

/// Sends a question and gives the answer as it comes.
abstract interface class Asker {
  /// The answer to [words] from [model] of [service], in pieces, ending
  /// with one [AskEnd]. Throws [AskFailure] when there is none. Cancelling
  /// the subscription ends the request.
  Stream<AskPart> ask(
    AiService service, {
    required String key,
    required String model,
    required String words,
  });
}

/// Asks over HTTPS, streaming the answer.
class HttpAsker implements Asker {
  HttpAsker({
    required this.version,
    this.bases = const {},
    this.patience = const Duration(seconds: 60),
    this.stall = const Duration(seconds: 30),
  });

  /// This build's version, to say who is asking.
  final String version;

  /// Where each service is reached instead, in tests.
  final Map<AiService, Uri> bases;

  /// How long the service may take to start answering.
  final Duration patience;

  /// How long an answer may pause part way.
  final Duration stall;

  @override
  Stream<AskPart> ask(
    AiService service, {
    required String key,
    required String model,
    required String words,
  }) {
    late StreamController<AskPart> out;
    HttpClient? client;
    var cancelled = false;

    Future<void> run() async {
      client = HttpClient()..connectionTimeout = patience;
      final failure = _Failures(service, model, key);
      try {
        final request = await client!
            .postUrl(service.endpoint(model, base: bases[service]))
            .timeout(patience);
        // Cancelled while connecting: nothing of the question, the key
        // least of all, is written.
        if (cancelled) {
          request.abort();
          return;
        }
        // A redirect would carry the key's header to wherever it points.
        request.followRedirects = false;
        request.headers
          ..contentType = ContentType.json
          ..set(HttpHeaders.userAgentHeader, 'Watson/$version');
        switch (service) {
          case AiService.anthropic:
            request.headers
              ..set('x-api-key', key)
              ..set('anthropic-version', '2026-10-21');
          case AiService.openai:
            request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $key');
          case AiService.gemini:
            request.headers.set('x-goog-api-key', key);
        }
        request.add(utf8.encode(jsonEncode(_body(service, model, words))));
        final response = await request.close().timeout(patience);
        if (response.statusCode != HttpStatus.ok) {
          final text = await _read(response);
          throw failure.forStatus(response.statusCode, text);
        }
        var ended = false;
        await for (final event in _events(response.timeout(stall))) {
          if (cancelled) return;
          for (final part in failure.parts(event)) {
            out.add(part);
            if (part is AskEnd) ended = true;
          }
          if (ended) break;
        }
        if (cancelled) return;
        // A stream that stops without saying why is an answer that
        // ended; OpenAI and Google may end it so.
        if (!ended) out.add(const AskEnd());
      } on AskFailure catch (error) {
        if (!cancelled) out.addError(error);
      } on TimeoutException {
        if (!cancelled) {
          out.addError(
            AskFailure('${service.company} took too long to answer.'),
          );
        }
      } on HandshakeException {
        if (!cancelled) {
          out.addError(
            AskFailure('Could not reach ${service.company} securely.'),
          );
        }
      } on IOException {
        if (!cancelled) {
          out.addError(AskFailure('Could not reach ${service.company}.'));
        }
      } on Object {
        // Anything else may quote what was sent, the key among it.
        if (!cancelled) {
          out.addError(AskFailure('${service.company} could not be asked.'));
        }
      } finally {
        client?.close(force: true);
        if (!out.isClosed) await out.close();
      }
    }

    out = StreamController<AskPart>(
      onListen: () => unawaited(run()),
      onCancel: () {
        cancelled = true;
        client?.close(force: true);
      },
    );
    return out.stream;
  }

  static Map<String, Object> _body(
    AiService service,
    String model,
    String words,
  ) => switch (service) {
    AiService.anthropic => {
      'model': model,
      'max_tokens': askLimit,
      'stream': true,
      'system': askInstruction,
      'messages': [
        {'role': 'user', 'content': words},
      ],
    },
    AiService.openai => {
      'model': model,
      'max_completion_tokens': askLimit,
      'stream': true,
      'messages': [
        {'role': 'developer', 'content': askInstruction},
        {'role': 'user', 'content': words},
      ],
    },
    AiService.gemini => {
      'systemInstruction': {
        'parts': [
          {'text': askInstruction},
        ],
      },
      'contents': [
        {
          'role': 'user',
          'parts': [
            {'text': words},
          ],
        },
      ],
      'generationConfig': {'maxOutputTokens': askLimit},
    },
  };

  /// An error's body: no more than is worth reading.
  static Future<String> _read(HttpClientResponse response) async {
    final bytes = <int>[];
    await for (final chunk in response.timeout(const Duration(seconds: 10))) {
      bytes.addAll(chunk);
      if (bytes.length > 16 * 1024) break;
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  /// The data of each server-sent event.
  static Stream<String> _events(Stream<List<int>> bytes) async* {
    final data = <String>[];
    await for (final line
        in bytes.transform(utf8.decoder).transform(const LineSplitter())) {
      if (line.isEmpty) {
        if (data.isNotEmpty) yield data.join('\n');
        data.clear();
      } else if (line.startsWith('data:')) {
        data.add(line.substring(5).trimLeft());
      }
    }
    if (data.isNotEmpty) yield data.join('\n');
  }
}

/// Reads what a service sends, and says what went wrong in words for
/// the user, never with the key in them.
class _Failures {
  _Failures(this.service, this.model, this.key);
  final AiService service;
  final String model;
  final String key;

  String get _company => service.company;

  /// The parts of the answer in one event's [data].
  List<AskPart> parts(String data) {
    if (data == '[DONE]') return const [AskEnd()];
    final Object? json;
    try {
      json = jsonDecode(data);
    } on FormatException {
      return const [];
    }
    if (json is! Map) return const [];
    if (json['error'] case final Object error) {
      throw AskFailure(
        _with('$_company stopped answering.', _message({'error': error})),
      );
    }
    return switch (service) {
      AiService.anthropic => _anthropic(json),
      AiService.openai => _openai(json),
      AiService.gemini => _gemini(json),
    };
  }

  List<AskPart> _anthropic(Map json) {
    switch (json['type']) {
      case 'content_block_delta':
        if (json['delta'] case {'type': 'text_delta', 'text': String text}) {
          return [AskText(text)];
        }
      case 'message_delta':
        if (json['delta'] case {'stop_reason': final String reason}) {
          return [
            AskEnd(
              cutShort: reason == 'max_tokens',
              declined: reason == 'refusal',
            ),
          ];
        }
      case 'message_stop':
        return const [AskEnd()];
    }
    return const [];
  }

  List<AskPart> _openai(Map json) {
    final choices = json['choices'];
    if (choices is! List || choices.isEmpty || choices.first is! Map) {
      return const [];
    }
    final choice = choices.first as Map;
    return [
      if (choice['delta'] case {'content': String text} when text.isNotEmpty)
        AskText(text),
      if (choice['finish_reason'] case final String reason)
        AskEnd(
          cutShort: reason == 'length',
          declined: reason == 'content_filter',
        ),
    ];
  }

  List<AskPart> _gemini(Map json) {
    final candidates = json['candidates'];
    if (candidates is! List || candidates.isEmpty || candidates.first is! Map) {
      // A question refused outright has no candidates, only a reason.
      if (json['promptFeedback'] case {'blockReason': String _}) {
        return const [AskEnd(declined: true)];
      }
      return const [];
    }
    final candidate = candidates.first as Map;
    final parts = switch (candidate['content']) {
      {'parts': List parts} => parts,
      _ => const [],
    };
    final reason = candidate['finishReason'];
    return [
      for (final part in parts)
        if (part case {'text': String text} when text.isNotEmpty) AskText(text),
      if (reason is String && reason != 'FINISH_REASON_UNSPECIFIED')
        AskEnd(
          cutShort: reason == 'MAX_TOKENS',
          declined: const {
            'SAFETY',
            'RECITATION',
            'BLOCKLIST',
            'PROHIBITED_CONTENT',
            'SPII',
          }.contains(reason),
        ),
    ];
  }

  /// What the service's answer [status] means for the user. [body] may
  /// be JSON or not: a proxy's page says no more than its status.
  AskFailure forStatus(int status, String body) {
    Object? json;
    try {
      json = jsonDecode(body);
    } on FormatException {
      json = null;
    }
    // Google may send its error as a list holding one.
    if (json case [final Map first, ...]) json = first;
    final message = json is Map ? _message(json) : '';
    final lower = message.toLowerCase();
    // Google answers a key it does not know with 400, not 401, and
    // OpenAI answers 403 to a country it does not serve, key or no key.
    final keyRefused =
        status == HttpStatus.unauthorized ||
        (status == HttpStatus.forbidden &&
            !RegExp(r'\b(country|region|territory)\b').hasMatch(lower)) ||
        (status == HttpStatus.badRequest && lower.contains('api key'));
    if (keyRefused) {
      return AskFailure(
        '$_company refused the key. Check it in Settings.',
        inSettings: true,
      );
    }
    if (status == HttpStatus.notFound) {
      return AskFailure(
        '$_company has no model “$model”. Check it in Settings.',
        inSettings: true,
      );
    }
    if (status == HttpStatus.tooManyRequests ||
        status == HttpStatus.paymentRequired) {
      return AskFailure(
        _with(
          '$_company says too many questions, or no credit left. Try '
          'again later.',
          message,
        ),
      );
    }
    if (status >= 500) {
      return AskFailure('$_company is busy. Try again.');
    }
    return _other(status, message);
  }

  AskFailure _other(int status, String message) =>
      AskFailure(_with('$_company answered $status.', message));

  /// [lead], then the service's own [message] on the same line.
  String _with(String lead, String message) =>
      message.isEmpty ? lead : '$lead ${shorten(message, 160)}';

  /// The service's own words from an error body, on one line, with
  /// nothing of the key in them.
  String _message(Map json) {
    final error = json['error'];
    final message = switch (error) {
      {'message': String message} => message,
      String message => message,
      _ => '',
    };
    final line = message.replaceAll(RegExp(r'\s+'), ' ').trim();
    // OpenAI names part of a refused key; no word with its start stays.
    final start = key.length >= 8 ? key.substring(0, 8) : null;
    return line
        .split(' ')
        .where(
          (word) =>
              !word.contains(key) &&
              (start == null || !word.contains(start)) &&
              !word.startsWith('sk-'),
        )
        .join(' ');
  }
}
