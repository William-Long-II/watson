import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watson/state/providers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the table ships in the app, as the bar reads it', () async {
    // The real provider, not the fakes' copy: this fails when
    // pubspec.yaml stops listing the table.
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final table = await container.read(emojiTableProvider.future);

    expect(table.entries.where((e) => e.isEmoji).length, greaterThan(1500));
    expect(table.entries.where((e) => e.isSymbol).length, greaterThan(400));
    expect(
      await rootBundle.loadString(emojiTableAsset),
      File(emojiTableAsset).readAsStringSync(),
    );
  });
}
