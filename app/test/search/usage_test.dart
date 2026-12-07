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

  test('counts survive a restart', () {
    open().record('app:a');
    expect(open().weight('app:a'), 1);
  });

  test('an unreadable file is set aside and counting starts again', () {
    file.writeAsStringSync('{not json');

    final usage = open();

    expect(usage.weight('app:a'), 0);
    expect(File('${file.path}.corrupt').readAsStringSync(), '{not json');
    usage.record('app:a');
    expect(open().weight('app:a'), 1);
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
