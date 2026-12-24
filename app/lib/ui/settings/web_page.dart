import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/settings.dart';
import '../../web/web_search.dart';
import '../theme.dart';
import 'controls.dart';

/// The sites the bar can search, and adding another.
class WebSearchesPage extends ConsumerStatefulWidget {
  const WebSearchesPage({super.key});

  @override
  ConsumerState<WebSearchesPage> createState() => _WebSearchesPageState();
}

class _WebSearchesPageState extends ConsumerState<WebSearchesPage> {
  final _keyword = TextEditingController();
  final _name = TextEditingController();
  final _url = TextEditingController();
  String? _problem;

  @override
  void dispose() {
    _keyword.dispose();
    _name.dispose();
    _url.dispose();
    super.dispose();
  }

  void _add() {
    final searches = ref.read(settingsProvider).webSearches;
    final search = WebSearch(
      keyword: _keyword.text.trim().toLowerCase(),
      name: _name.text.trim(),
      url: _url.text.trim(),
    );
    final problem = search.problem(
      searches,
      reserved: {
        ...ref.read(settingsProvider).keywords.all,
        for (final script in ref.read(settingsProvider).scripts) script.keyword,
      },
      bare: {
        for (final scene in ref.read(settingsProvider).scenes) scene.keyword,
        for (final snippet in ref.read(settingsProvider).snippets)
          snippet.keyword,
      }..remove(''),
    );
    setState(() => _problem = problem);
    if (problem != null) return;
    ref.read(settingsProvider.notifier).setWebSearches([...searches, search]);
    _keyword.clear();
    _name.clear();
    _url.clear();
  }

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    final searches = ref.watch(settingsProvider.select((s) => s.webSearches));
    final offer = ref.watch(settingsProvider.select((s) => s.webOffer));
    final settings = ref.read(settingsProvider.notifier);
    final first = WebSearch.offered(searches);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroup(
          title: 'Searches',
          children: [
            if (searches.isEmpty)
              const SettingsRow(
                title: 'No searches',
                detail:
                    'Add one below, or bring back the ones Watson came with.',
              ),
            for (final search in searches)
              SettingsRow(
                key: ValueKey('web-${search.keyword}'),
                title: search.name,
                detail: search.url,
                leading: KeyCap(search.keyword),
                control: Tooltip(
                  message: 'Remove ${search.name}',
                  child: Pressable(
                    label: 'Remove ${search.name}',
                    onPressed: () => settings.setWebSearches([
                      for (final other in searches)
                        if (other != search) other,
                    ]),
                    builder: (context, hovered, focused) => Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: hovered ? palette.ink(0x14) : null,
                        borderRadius: BorderRadius.circular(7),
                        border: focusRing(palette, focused),
                      ),
                      child: Icon(
                        Icons.close_rounded,
                        size: 14,
                        color: palette.dim,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        SettingsGroup(
          title: 'Add a search',
          padding: const EdgeInsets.all(14),
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    SizedBox(
                      width: 96,
                      child: SettingsInput(
                        controller: _keyword,
                        hint: 'Keyword',
                        mono: true,
                        onSubmitted: _add,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SettingsInput(
                        controller: _name,
                        hint: 'Name',
                        onSubmitted: _add,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: SettingsInput(
                        controller: _url,
                        hint: 'https://example.com/search?q={query}',
                        mono: true,
                        onSubmitted: _add,
                      ),
                    ),
                    const SizedBox(width: 8),
                    SettingsButton(label: 'Add', onPressed: _add),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  _problem ??
                      'Put {query} where the words go, or leave it out to '
                          'open the page by its keyword alone.',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: _problem != null ? palette.warnText : palette.dim,
                  ),
                ),
              ],
            ),
          ],
        ),
        SettingsGroup(
          title: 'Options',
          children: [
            SettingsRow(
              title: 'Offer a web search for anything typed',
              detail: first == null
                  ? 'Needs a search above with {query} in its address.'
                  : 'The last row searches ${first.name}, the first '
                        'in the list that takes words.',
              control: SettingsSwitch(
                label: 'Offer a web search for anything typed',
                value: offer,
                onChanged: settings.setWebOffer,
              ),
            ),
            SettingsRow(
              title: 'Watson\'s own list',
              detail: 'Put back the searches Watson came with.',
              control: SettingsButton(
                label: 'Restore',
                onPressed:
                    searches.length == WebSearch.defaults.length &&
                        [
                          for (final (i, s) in searches.indexed)
                            s == WebSearch.defaults[i],
                        ].every((same) => same)
                    ? null
                    : () => settings.setWebSearches(WebSearch.defaults),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
