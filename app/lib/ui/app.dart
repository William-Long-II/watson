import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../state/settings.dart';

import 'bar.dart';
import 'theme.dart';

class WatsonApp extends ConsumerWidget {
  const WatsonApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(settingsProvider.select((s) => s.theme));
    return MaterialApp(
      title: 'Watson',
      debugShowCheckedModeBanner: false,
      theme: watsonTheme(Brightness.light),
      darkTheme: watsonTheme(Brightness.dark),
      themeMode: switch (theme) {
        ThemeChoice.system => ThemeMode.system,
        ThemeChoice.light => ThemeMode.light,
        ThemeChoice.dark => ThemeMode.dark,
      },
      home: const Bar(),
    );
  }
}
