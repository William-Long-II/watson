import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:watson/commands/commands_source.dart';
import 'package:watson/platform/platform.dart';
import 'package:watson/search/result.dart';

void main() {
  final source = CommandsSource(clipboardHistory: true);

  List<String> titles(String query) => [
    for (final result in source.search(query)) result.title,
  ];

  test('each is found by name, as the computer it runs on calls it', () {
    expect(titles('lock'), ['Lock Screen']);
    expect(titles('sleep'), ['Sleep']);
    expect(titles('restart'), ['Restart']);
    expect(titles('shut down'), ['Shut Down']);
    expect(
      titles(Platform.isMacOS ? 'log out' : 'sign out'),
      contains(Platform.isMacOS ? 'Log Out' : 'Sign Out'),
    );
    expect(
      titles('empty'),
      contains(Platform.isWindows ? 'Empty Recycle Bin' : 'Empty Trash'),
    );
  });

  test('only by letters typed together', () {
    expect(titles('cb'), ['Clipboard History']);
    expect(titles('rst'), isNot(contains('Restart')));
  });

  test('what cannot be taken back asks first; the rest do not', () {
    SearchResult row(String query) => source.search(query).first;
    final restart = row('restart');

    expect(restart.subtitle, 'Asks first');
    expect(restart.action.label, 'Restart');
    expect(restart.action.confirm, 'Enter again to restart');
    expect(row('lock').action.confirm, isNull);
    expect(row('sleep').action.confirm, isNull);
    for (final command in [
      SystemCommand.shutDown,
      SystemCommand.signOut,
      SystemCommand.emptyTrash,
    ]) {
      expect(RunSystemCommand(command).confirm, isNotNull);
    }
    expect(RunSystemCommand(SystemCommand.emptyTrash).label, 'Empty');
    expect(RunSystemCommand(SystemCommand.shutDown).label, 'Shut down');
    expect(RunSystemCommand(SystemCommand.lock).label, 'Lock');
    expect(
      RunSystemCommand(SystemCommand.signOut).label,
      Platform.isMacOS ? 'Log out' : 'Sign out',
    );
    // Not learned, so never first from habit.
    expect(restart.remembered, isFalse);
    expect(row('lock').remembered, isTrue);
  });
}
