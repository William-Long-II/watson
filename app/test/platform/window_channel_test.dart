import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/platform/channel_platform.dart';
import 'package:watson/platform/platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a window change is asked in the words each runner reads', () async {
    final asked = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('watson/window');
    messenger.setMockMethodCallHandler(channel, (call) async {
      asked.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    for (final change in WindowChange.values) {
      await ChannelWindowSwitcher().change(7, change);
    }
    // No window named: the one with the keyboard.
    await ChannelWindowSwitcher().change(null, WindowChange.leftHalf);

    // The runners match these names, so a rename here must be one there.
    expect([
      for (final call in asked) call.method,
    ], everyElement('changeWindow'));
    expect(
      [for (final call in asked) call.arguments],
      [
        {'window': 7, 'change': 'minimise'},
        {'window': 7, 'change': 'nextScreen'},
        {'window': 7, 'change': 'close'},
        {'window': 7, 'change': 'leftHalf'},
        {'window': 7, 'change': 'rightHalf'},
        {'window': 7, 'change': 'maximise'},
        {'window': 7, 'change': 'centre'},
        {'change': 'leftHalf'},
      ],
    );
  });

  test('what a browser adds after a tab\'s title is left off', () {
    String title(String name) => ChannelWindowSwitcher.tabTitle(name);

    expect(title('Inbox - Memory usage - 21.0 MB'), 'Inbox');
    expect(title('Inbox - Memory usage - 1,204 MB'), 'Inbox');
    expect(title('Inbox'), 'Inbox');
    expect(title('Memory usage - a guide'), 'Memory usage - a guide');
  });
}
