import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../state/settings.dart';

import 'bar.dart';
import 'schemes.dart';
import 'theme.dart';

class WatsonApp extends ConsumerWidget {
  const WatsonApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(settingsProvider.select((s) => s.theme));
    final scheme = Scheme.find(
      ref.watch(settingsProvider.select((s) => s.scheme)),
      ref.watch(settingsProvider.select((s) => s.customSchemes)),
    );
    return MaterialApp(
      title: 'Watson',
      debugShowCheckedModeBanner: false,
      // A named scheme brings its own colours, whatever the theme.
      theme: watsonTheme(scheme.palette ?? Palette.light),
      darkTheme: watsonTheme(scheme.palette ?? Palette.dark),
      themeMode: switch (theme) {
        ThemeChoice.system => ThemeMode.system,
        ThemeChoice.light => ThemeMode.light,
        ThemeChoice.dark => ThemeMode.dark,
      },
      home: const Bar(),
    );
  }
}
