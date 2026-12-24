import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:watson/search/usage.dart';

void main() {
  late Directory temp;
  late File file;
  var now = DateTime(2026, 12, 1);

  setUp(() {
    temp = Directory.systemTemp.createTempSync('watson_usage_test');
    file = File('${temp.path}/usage.json');
    now = DateTime(2026, 12, 1);
  });

  tearDown(() => temp.deleteSync(recursive: true));

  UsageStore open() => UsageStore(file: file, now: () => now);

  double learned(UsageStore usage, String typed, String id) =>
      usage.weightsAfter(typed)?.call(id) ?? 0;

  test('something never opened weighs nothing', () {
    expect(open().weight('app:a'), 0);
  });

  test('each use adds one, and a half-life halves it', () {
    final usage = open()
      ..record('app:a')
      ..record('app:a');
    expect(usage.weight('app:a'), 2);

    now = now.add(UsageStore.halfLife);
    expect(usage.weight('app:a'), closeTo(1, 0.001));
  });

  test('the start of the first word is learned, each start of it', () {
    final usage = open()..record('app:cal', typed: '  CalENDAR app');
    double after(String typed) => learned(usage, typed, 'app:cal');

    expect(after('c'), 1);
    expect(after('cal'), 1);
    expect(after('cale'), 1);
    // Only the first four letters of the first word count.
    expect(after('calendar'), 1);
    expect(after('calends'), 1);
    expect(after('cal app'), 1);
    expect(usage.weightsAfter('x'), isNull);
    expect(learned(usage, 'c', 'app:other'), 0);

    now = now.add(UsageStore.halfLife);
    expect(after('c'), closeTo(0.5, 0.001));
  });

  test('what is learned survives a restart, and Clear forgets it', () {
    open().record('app:cal', typed: 'cal');
    expect(learned(open(), 'ca', 'app:cal'), 1);

    open().clear();
    expect(learned(open(), 'ca', 'app:cal'), 0);
  });

  test('a file from before anything was learned still reads', () {
    file.writeAsStringSync(
      '{"version":1,"entries":{"app:a":{"count":3,'
      '"last":${now.millisecondsSinceEpoch}}}}',
    );
    final usage = open();

    expect(usage.weight('app:a'), 3);
    expect(learned(usage, 'a', 'app:a'), 0);
  });

  test('only so much is learned; the longest unused goes first', () {
    final usage = open();
    // One letter typed teaches one pair.
    for (var i = 0; i <= UsageStore.learnedLimit; i++) {
      now = now.add(const Duration(minutes: 1));
      usage.record('app:$i', typed: 'q');
    }

    expect(learned(usage, 'q', 'app:0'), 0);
    expect(learned(usage, 'q', 'app:1'), greaterThan(0));
    expect(
      learned(usage, 'q', 'app:${UsageStore.learnedLimit}'),
      greaterThan(0),
    );
  });

  test('a file whose learning will not read is set aside whole', () {
    file.writeAsStringSync(
      '{"version":2,"entries":{"app:a":{"count":3,'
      '"last":${now.millisecondsSinceEpoch}}},"after":{"a":{"app:a":'
      '{"count":1,"last":${now.millisecondsSinceEpoch}}},"b":5}}',
    );
    final usage = open();

    expect(File('${file.path}.unreadable').existsSync(), isTrue);
    expect(usage.weight('app:a'), 0);
    expect(usage.weightsAfter('a'), isNull);
  });

  test('counts survive a restart', () {
    open().record('app:a');
    expect(open().weight('app:a'), 1);
  });

  test('an unreadable file is set aside and counting starts again', () {
    file.writeAsStringSync('{not json');

    final usage = open();

    expect(usage.weight('app:a'), 0);
    expect(File('${file.path}.unreadable').readAsStringSync(), '{not json');
    usage.record('app:a');
    expect(open().weight('app:a'), 1);
  });

  test('clearing forgets counts that were set aside too', () {
    file.writeAsStringSync('{not json');

    open().clear();

    expect(File('${file.path}.unreadable').existsSync(), isFalse);
  });

  test('a clock that moved backwards does not inflate the weight', () {
    final usage = open()..record('app:a');
    now = now.subtract(const Duration(days: 30));
    expect(usage.weight('app:a'), 1);
  });

  test('what has not been opened for a year is forgotten', () {
    open().record('app:old');
    now = now.add(UsageStore.forgotten + const Duration(days: 1));

    final later = open()..record('app:new');
    expect(later.weight('app:old'), 0);
    expect(file.readAsStringSync(), isNot(contains('app:old')));
    expect(file.readAsStringSync(), contains('app:new'));
  });
}
