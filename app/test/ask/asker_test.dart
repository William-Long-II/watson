import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:watson/ask/asker.dart';

/// A stand-in for each service on this computer, answering as a test
/// says, and keeping what was asked.
class FakeService {
  late HttpServer _server;
  final asked = <({HttpRequest request, Map<String, Object?> body})>[];
  late Future<void> Function(HttpRequest request) answer;

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((request) async {
      final text = await utf8.decodeStream(request);
      asked.add((
        request: request,
        body: jsonDecode(text) as Map<String, Object?>,
      ));
      // Each piece goes as it is written, as a service streams it.
      request.response.bufferOutput = false;
      await answer(request);
    });
  }

  Uri get base => Uri.parse('http://127.0.0.1:${_server.port}');

  Future<void> close() => _server.close(force: true);
}

Future<void> sse(HttpRequest request, List<String> events) async {
  request.response.headers.contentType = ContentType(
    'text',
    'event-stream',
    charset: 'utf-8',
  );
  for (final event in events) {
    request.response.write('data: $event\n\n');
  }
  await request.response.close();
}

Future<void> status(HttpRequest request, int code, Object body) async {
  request.response
    ..statusCode = code
    ..headers.contentType = ContentType.json
    ..write(jsonEncode(body));
  await request.response.close();
}

void main() {
  late FakeService service;
  const key = 'sk-test-0123456789abcdef';

  setUp(() async {
    service = FakeService();
    await service.start();
  });
  tearDown(() => service.close());

  HttpAsker asker({
    Duration patience = const Duration(seconds: 5),
    Duration stall = const Duration(seconds: 5),
  }) => HttpAsker(
    version: '9.9.9',
    bases: {for (final each in AiService.values) each: service.base},
    patience: patience,
    stall: stall,
  );

  Future<List<AskPart>> ask(
    AiService to, {
    String words = 'what is a launcher',
    String? model,
    HttpAsker? using,
  }) => (using ?? asker())
      .ask(to, key: key, model: model ?? to.standardModel, words: words)
      .toList();

  String textOf(List<AskPart> parts) =>
      parts.whereType<AskText>().map((part) => part.text).join();

  group('what is sent', () {
    setUp(() => service.answer = (request) => sse(request, ['[DONE]']));

    test('to Anthropic: the words, the instruction, the model and the '
        'limit, with the key in its header', () async {
      await ask(AiService.anthropic);

      final (:request, :body) = service.asked.single;
      expect(request.method, 'POST');
      expect(request.uri.path, '/v1/messages');
      expect(request.uri.query, isEmpty);
      expect(request.headers.value('x-api-key'), key);
      expect(request.headers.value('anthropic-version'), '2026-10-21');
      expect(request.headers.value('user-agent'), 'Watson/9.9.9');
      expect(body, {
        'model': 'claude-haiku-5-5',
        'max_tokens': askLimit,
        'stream': true,
        'system': askInstruction,
        'messages': [
          {'role': 'user', 'content': 'what is a launcher'},
        ],
      });
    });

    test('to OpenAI, likewise', () async {
      await ask(AiService.openai);

      final (:request, :body) = service.asked.single;
      expect(request.uri.path, '/v1/chat/completions');
      expect(request.headers.value('authorization'), 'Bearer $key');
      expect(body, {
        'model': 'gpt-6-luna',
        'max_completion_tokens': askLimit,
        'stream': true,
        'messages': [
          {'role': 'developer', 'content': askInstruction},
          {'role': 'user', 'content': 'what is a launcher'},
        ],
      });
    });

    test('to Google, likewise, the key never in the address', () async {
      await ask(AiService.gemini, model: 'gemini/odd name');

      final (:request, :body) = service.asked.single;
      expect(
        request.uri.path,
        '/v1beta/models/gemini%2Fodd%20name:streamGenerateContent',
      );
      expect(request.uri.queryParameters, {'alt': 'sse'});
      expect(request.headers.value('x-goog-api-key'), key);
      expect(body, {
        'systemInstruction': {
          'parts': [
            {'text': askInstruction},
          ],
        },
        'contents': [
          {
            'role': 'user',
            'parts': [
              {'text': 'what is a launcher'},
            ],
          },
        ],
        'generationConfig': {'maxOutputTokens': askLimit},
      });
    });

    test('no service is told the key anywhere but its header', () async {
      for (final each in AiService.values) {
        await ask(each);
      }
      for (final (:request, :body) in service.asked) {
        expect(request.uri.toString(), isNot(contains(key)));
        expect(jsonEncode(body), isNot(contains(key)));
      }
    });
  });

  group('the answer comes in pieces', () {
    test('from Anthropic', () async {
      service.answer = (request) => sse(request, [
        '{"type":"message_start","message":{}}',
        '{"type":"content_block_start","index":0}',
        '{"type":"ping"}',
        '{"type":"content_block_delta","delta":{"type":"text_delta","text":"A "}}',
        '{"type":"content_block_delta","delta":{"type":"text_delta","text":"launcher."}}',
        '{"type":"message_delta","delta":{"stop_reason":"end_turn"}}',
        '{"type":"message_stop"}',
      ]);

      final parts = await ask(AiService.anthropic);

      expect(textOf(parts), 'A launcher.');
      expect(parts.last, isA<AskEnd>());
      expect(parts.whereType<AskEnd>(), hasLength(1));
      expect((parts.last as AskEnd).cutShort, isFalse);
    });

    test('from OpenAI', () async {
      service.answer = (request) => sse(request, [
        '{"choices":[{"delta":{"role":"assistant","content":""}}]}',
        '{"choices":[{"delta":{"content":"A "}}]}',
        '{"choices":[{"delta":{"content":"launcher."}}]}',
        '{"choices":[{"delta":{},"finish_reason":"stop"}]}',
        '[DONE]',
      ]);

      final parts = await ask(AiService.openai);

      expect(textOf(parts), 'A launcher.');
      expect(parts.whereType<AskEnd>(), hasLength(1));
    });

    test('from Google', () async {
      service.answer = (request) => sse(request, [
        '{"candidates":[{"content":{"parts":[{"text":"A "}]}}]}',
        '{"candidates":[{"content":{"parts":[{"text":"launcher."}]},'
            '"finishReason":"STOP"}]}',
      ]);

      final parts = await ask(AiService.gemini);

      expect(textOf(parts), 'A launcher.');
      expect(parts.whereType<AskEnd>(), hasLength(1));
    });

    test('ending at the limit is said, by each service', () async {
      final ends = {
        AiService.anthropic:
            '{"type":"message_delta","delta":{"stop_reason":"max_tokens"}}',
        AiService.openai: '{"choices":[{"delta":{},"finish_reason":"length"}]}',
        AiService.gemini: '{"candidates":[{"content":{"parts":[]},"finishReason":"MAX_TOKENS"}]}',
      };
      for (final MapEntry(key: each, value: end) in ends.entries) {
        service.answer = (request) => sse(request, [end]);
        final parts = await ask(each);
        expect((parts.last as AskEnd).cutShort, isTrue, reason: each.name);
      }
    });

    test('a refusal is said, by each service', () async {
      final ends = {
        AiService.anthropic:
            '{"type":"message_delta","delta":{"stop_reason":"refusal"}}',
        AiService.openai:
            '{"choices":[{"delta":{},"finish_reason":"content_filter"}]}',
        AiService.gemini: '{"promptFeedback":{"blockReason":"SAFETY"}}',
      };
      for (final MapEntry(key: each, value: end) in ends.entries) {
        service.answer = (request) => sse(request, [end]);
        final parts = await ask(each);
        expect((parts.last as AskEnd).declined, isTrue, reason: each.name);
      }
    });

    test('a stream that just stops is an answer that ended', () async {
      service.answer = (request) =>
          sse(request, ['{"choices":[{"delta":{"content":"Yes."}}]}']);

      final parts = await ask(AiService.openai);

      expect(textOf(parts), 'Yes.');
      expect(parts.last, isA<AskEnd>());
    });
  });

  group('when there is no answer', () {
    Future<AskFailure> failure(AiService to, {HttpAsker? using}) async {
      try {
        await ask(to, using: using);
      } on AskFailure catch (failure) {
        return failure;
      }
      fail('An answer came');
    }

    test('a refused key is to be checked in Settings', () async {
      service.answer = (request) => status(request, 401, {
        'type': 'error',
        'error': {
          'type': 'authentication_error',
          'message': 'invalid x-api-key',
        },
      });

      final why = await failure(AiService.anthropic);

      expect(why.message, 'Anthropic refused the key. Check it in Settings.');
      expect(why.inSettings, isTrue);
    });

    test('Google refuses a key with 400, which is said the same way', () async {
      service.answer = (request) => status(request, 400, {
        'error': {
          'code': 400,
          'message': 'API key not valid. Please pass a valid API key.',
          'status': 'INVALID_ARGUMENT',
        },
      });

      final why = await failure(AiService.gemini);

      expect(why.message, 'Google refused the key. Check it in Settings.');
      expect(why.inSettings, isTrue);
    });

    test('an unknown model is named', () async {
      service.answer = (request) => status(request, 404, {
        'error': {'message': 'model not found'},
      });

      final why = await failure(AiService.openai);

      expect(
        why.message,
        'OpenAI has no model “gpt-6-luna”. Check it in Settings.',
      );
      expect(why.inSettings, isTrue);
    });

    test('too many questions, or no credit, says what the service said, '
        'with nothing of the key', () async {
      service.answer = (request) => status(request, 429, {
        'error': {
          'message':
              'Rate limit reached for key sk-test-01******cdef. Retry soon.',
        },
      });

      final why = await failure(AiService.openai);

      expect(
        why.message,
        'OpenAI says too many questions, or no credit left. Try again '
        'later. Rate limit reached for key Retry soon.',
      );
      expect(why.message, isNot(contains('sk-test')));
      expect(why.inSettings, isFalse);
    });

    test('a busy or broken service is to be asked again', () async {
      for (final code in [500, 529]) {
        service.answer = (request) => status(request, code, {
          'type': 'error',
          'error': {'type': 'overloaded_error', 'message': 'Overloaded'},
        });

        final why = await failure(AiService.anthropic);

        expect(why.message, 'Anthropic is busy. Try again.');
      }
    });

    test('anything else gives its number and the service\'s words', () async {
      service.answer = (request) => status(request, 400, {
        'error': {'message': 'max_tokens:\n  too large'},
      });

      final why = await failure(AiService.anthropic);

      expect(why.message, 'Anthropic answered 400. max_tokens: too large');
    });

    test('a page that is not JSON still says what its status means', () async {
      Future<void> page(HttpRequest request, int code) async {
        request.response
          ..statusCode = code
          ..headers.contentType = ContentType.html
          ..write('<html><body>$code</body></html>');
        await request.response.close();
      }

      service.answer = (request) => page(request, 502);
      expect(
        (await failure(AiService.openai)).message,
        'OpenAI is busy. Try again.',
      );

      service.answer = (request) => page(request, 429);
      expect(
        (await failure(AiService.openai)).message,
        'OpenAI says too many questions, or no credit left. Try again later.',
      );
    });

    test('an error sent as a list keeps its words', () async {
      service.answer = (request) => status(request, 400, [
        {
          'error': {'code': 400, 'message': 'Bad contents', 'status': 'X'},
        },
      ]);

      final why = await failure(AiService.gemini);

      expect(why.message, 'Google answered 400. Bad contents');
    });

    test('a country the service does not serve is not a refused key', () async {
      service.answer = (request) => status(request, 403, {
        'error': {
          'code': 'unsupported_country_region_territory',
          'message': 'Country, region, or territory not supported',
        },
      });

      final why = await failure(AiService.openai);

      expect(
        why.message,
        'OpenAI answered 403. Country, region, or territory not supported',
      );
      expect(why.inSettings, isFalse);
    });

    test(
      'a redirect is not followed, so no key goes to another host',
      () async {
        final elsewhere = await HttpServer.bind(
          InternetAddress.loopbackIPv4,
          0,
        );
        addTearDown(() => elsewhere.close(force: true));
        final reached = <HttpHeaders>[];
        elsewhere.listen((request) async {
          reached.add(request.headers);
          await request.drain<void>();
          await sse(request, ['[DONE]']);
        });
        service.answer = (request) async {
          request.response
            ..statusCode = HttpStatus.seeOther
            ..headers.set(
              HttpHeaders.locationHeader,
              'http://127.0.0.1:${elsewhere.port}/v1/messages',
            );
          await request.response.close();
        };

        for (final to in AiService.values) {
          final why = await failure(to);
          expect(why.message, '${to.company} answered 303.');
        }
        expect(reached, isEmpty);
      },
    );

    test('an error part way through the answer is said', () async {
      service.answer = (request) => sse(request, [
        '{"type":"content_block_delta","delta":{"type":"text_delta","text":"Hal"}}',
        '{"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}',
      ]);
      final parts = <AskPart>[];
      Object? error;

      await asker()
          .ask(
            AiService.anthropic,
            key: key,
            model: 'claude-haiku-5-5',
            words: 'hi',
          )
          .handleError((Object e) => error = e)
          .forEach(parts.add);

      expect(textOf(parts), 'Hal');
      expect('$error', 'Anthropic stopped answering. Overloaded');
    });

    test('a service that is not there cannot be reached', () async {
      service.answer = (request) async {};
      final using = asker();
      await service.close();

      final why = await failure(AiService.anthropic, using: using);

      expect(why.message, 'Could not reach Anthropic.');
    });

    test('a service that does not start answering took too long', () async {
      final hold = Completer<void>();
      addTearDown(hold.complete);
      service.answer = (request) => hold.future;

      final why = await failure(
        AiService.anthropic,
        using: asker(patience: const Duration(milliseconds: 200)),
      );

      expect(why.message, 'Anthropic took too long to answer.');
    });

    test(
      'an answer that stops part way took too long, keeping what came',
      () async {
        final hold = Completer<void>();
        addTearDown(hold.complete);
        service.answer = (request) async {
          request.response.write(
            'data: {"choices":[{"delta":{"content":"Par"}}]}\n\n',
          );
          await request.response.flush();
          await hold.future;
        };
        final parts = <AskPart>[];
        Object? error;

        await asker(stall: const Duration(milliseconds: 200))
            .ask(AiService.openai, key: key, model: 'gpt-6-luna', words: 'hi')
            .handleError((Object e) => error = e)
            .forEach(parts.add);

        expect(textOf(parts), 'Par');
        expect('$error', 'OpenAI took too long to answer.');
      },
    );
  });

  test('letting go of the answer ends the request', () async {
    // Below HTTP, so the end of the connection itself is seen.
    final raw = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(raw.close);
    final gone = Completer<void>();
    raw.listen((socket) {
      var answered = false;
      socket.listen(
        (_) {
          if (answered) return;
          answered = true;
          socket.write(
            'HTTP/1.1 200 OK\r\n'
            'Content-Type: text/event-stream\r\n'
            'Transfer-Encoding: chunked\r\n\r\n',
          );
          const event = 'data: {"choices":[{"delta":{"content":"a"}}]}\n\n';
          socket.write(
            '${utf8.encode(event).length.toRadixString(16)}\r\n$event\r\n',
          );
        },
        onDone: () {
          if (!gone.isCompleted) gone.complete();
          socket.destroy();
        },
        onError: (Object _) {
          if (!gone.isCompleted) gone.complete();
        },
      );
    });
    final first = Completer<void>();
    final listening =
        HttpAsker(
              version: '1',
              bases: {
                AiService.openai: Uri.parse('http://127.0.0.1:${raw.port}'),
              },
            )
            .ask(AiService.openai, key: key, model: 'gpt-6-luna', words: 'hi')
            .listen((_) {
              if (!first.isCompleted) first.complete();
            });
    await first.future.timeout(const Duration(seconds: 5));

    await listening.cancel();

    await gone.future.timeout(const Duration(seconds: 5));
  });

  test('a question let go of at once is never sent', () async {
    service.answer = (request) => sse(request, ['[DONE]']);
    final using = asker();

    for (var i = 0; i < 30; i++) {
      final listening = using
          .ask(
            AiService.anthropic,
            key: key,
            model: 'claude-haiku-5-5',
            words: 'let go $i',
          )
          .listen((_) {});
      await listening.cancel();
    }
    // One asked to the end, so any let go of before it have had their
    // time to arrive.
    await ask(AiService.anthropic, words: 'kept', using: using);
    await Future<void>.delayed(const Duration(milliseconds: 200));

    expect(
      [for (final each in service.asked) (each.body['messages']! as List)],
      [
        [
          {'role': 'user', 'content': 'kept'},
        ],
      ],
    );
  });
}
