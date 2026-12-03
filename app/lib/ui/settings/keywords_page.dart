import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../search/keywords.dart';
import '../../state/settings.dart';
import 'controls.dart';

/// The keyword of each of Watson's own lists, in a field that takes
/// effect as soon as what is typed in it can be used.
class KeywordsPage extends ConsumerStatefulWidget {
  const KeywordsPage({super.key});

  @override
  ConsumerState<KeywordsPage> createState() => _KeywordsPageState();
}

class _KeywordsPageState extends ConsumerState<KeywordsPage> {
  late final _fields = {
    for (final keyword in Keyword.values)
      keyword: TextEditingController(
        text: ref.read(settingsProvider).keywords[keyword],
      ),
  };

  /// What is wrong with what a field holds now, if anything.
  final _problems = <Keyword, String>{};

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  void _typed(Keyword keyword, String text) {
    final settings = ref.read(settingsProvider);
    final value = text.trim();
    final problem = settings.keywords.problem(
      keyword,
      value,
      taken: {
        for (final snippet in settings.snippets)
          if (snippet.keyword.isNotEmpty)
            snippet.keyword: 'the snippet ${snippet.name}',
        for (final scene in settings.scenes)
          if (scene.keyword.isNotEmpty)
            scene.keyword: 'the scene ${scene.name}',
        for (final script in settings.scripts)
          script.keyword: 'the script ${script.name}',
        for (final search in settings.webSearches)
          search.keyword: 'the web search ${search.name}',
      },
    );
    setState(() {
      if (problem == null) {
        _problems.remove(keyword);
      } else {
        _problems[keyword] = problem;
      }
    });
    if (problem != null) return;
    ref
        .read(settingsProvider.notifier)
        .setKeywords(settings.keywords.change(keyword, value));
  }

  void _restore() {
    ref.read(settingsProvider.notifier).setKeywords(const Keywords());
    setState(_problems.clear);
    for (final MapEntry(:key, :value) in _fields.entries) {
      value.text = key.standard;
    }
  }

  @override
  Widget build(BuildContext context) {
    final keywords = ref.watch(settingsProvider.select((s) => s.keywords));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroup(
          title: 'Keywords',
          children: [
            for (final keyword in Keyword.values)
              SettingsRow(
                key: ValueKey('keyword-${keyword.name}'),
                title: keyword.label,
                detail: keyword.lists,
                note: _problems.containsKey(keyword)
                    ? '${_problems[keyword]} Still using '
                          '${keywords[keyword]}.'
                    : null,
                control: SizedBox(
                  width: 84,
                  child: SettingsInput(
                    controller: _fields[keyword]!,
                    hint: keyword.standard,
                    mono: true,
                    onChanged: (text) => _typed(keyword, text),
                  ),
                ),
              ),
          ],
        ),
        SettingsGroup(
          title: 'Options',
          children: [
            SettingsRow(
              title: 'Watson\'s own keywords',
              detail: [for (final keyword in Keyword.values) keyword.standard]
                  .join(', '),
              control: SettingsButton(
                label: 'Restore',
                onPressed: keywords.isStandard && _problems.isEmpty
                    ? null
                    : _restore,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
