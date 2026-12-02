import 'package:material_ui/material_ui.dart';

import 'bar.dart';
import 'theme.dart';

class WatsonApp extends StatelessWidget {
  const WatsonApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Watson',
      debugShowCheckedModeBanner: false,
      theme: watsonTheme(Brightness.light),
      darkTheme: watsonTheme(Brightness.dark),
      home: const Bar(),
    );
  }
}
