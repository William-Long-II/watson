import 'package:flutter_test/flutter_test.dart';
import 'package:watson/platform/windows/windows_platform.dart';

void main() {
  test('what a browser adds after a tab\'s title is left off', () {
    String title(String name) => WindowsWindowSwitcher.tabTitle(name);

    expect(title('Inbox - Memory usage - 21.0 MB'), 'Inbox');
    expect(title('Inbox - Memory usage - 1,204 MB'), 'Inbox');
    expect(title('Inbox'), 'Inbox');
    expect(title('Memory usage - a guide'), 'Memory usage - a guide');
  });
}
