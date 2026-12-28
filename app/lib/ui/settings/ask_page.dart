import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../ask/asker.dart';
import '../../platform/platform.dart';
import '../../search/keywords.dart';
import '../../state/providers.dart';
import '../../state/settings.dart';
import 'controls.dart';

/// Asking an AI: off until the user turns it on and gives a key, which
/// is kept in the OS's own store and never in Watson's files.
class AskPage extends ConsumerStatefulWidget {
  const AskPage({super.key});

  @override
  ConsumerState<AskPage> createState() => _AskPageState();
}

class _AskPageState extends ConsumerState<AskPage> {
  final _key = TextEditingController();
  late final _model = TextEditingController(
    text: ref.read(settingsProvider).askModel ?? '',
  );

  /// Why the last key could not be saved or removed.
  String? _keyProblem;
  var _saving = false;

  static final _store = Platform.isWindows
      ? 'Credential Manager'
      : Platform.isMacOS
      ? 'the Keychain'
      : 'your keyring';

  @override
  void dispose() {
    _key.dispose();
    _model.dispose();
    super.dispose();
  }

  Future<void> _keep(AiService service, String? key) async {
    setState(() {
      _saving = true;
      _keyProblem = null;
    });
    final store = ref.read(keyStoreProvider);
    try {
      if (key == null) {
        await store.delete(service.keyName);
      } else {
        await store.write(service.keyName, key);
        _key.clear();
      }
    } on KeyStoreFailure catch (failure) {
      _keyProblem = failure.message;
    }
    ref.invalidate(savedKeyProvider(service));
    if (mounted) setState(() => _saving = false);
  }

  /// What every service's key is made of: letters, digits and signs,
  /// with no spaces. Anything else could not go in a request's header.
  static final _keyShape = RegExp(r'^[!-~]+$');

  void _save(AiService service) {
    final key = _key.text.trim();
    if (key.isEmpty) return;
    if (!_keyShape.hasMatch(key)) {
      setState(
        () => _keyProblem =
            'A key is letters, digits and signs, with no spaces. Copy it '
            'again from ${service.company}.',
      );
      return;
    }
    _keep(service, key);
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.read(settingsProvider.notifier);
    final on = ref.watch(settingsProvider.select((s) => s.askAi));
    final service = ref.watch(settingsProvider.select((s) => s.askService));
    final keyword = ref.watch(
      settingsProvider.select((s) => s.keywords[Keyword.ask]),
    );
    final saved = ref.watch(savedKeyProvider(service));
    final key = saved.value;
    final company = service.company;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroup(
          title: 'Ask an AI',
          children: [
            SettingsRow(
              title: 'Ask an AI',
              detail:
                  'Type $keyword, a space and a question; Enter sends it '
                  'to $company with your own key.',
              remark: on && saved.hasValue && key == null
                  ? 'Add a key below to start.'
                  : null,
              control: SettingsSwitch(
                label: 'Ask an AI',
                value: on,
                onChanged: settings.setAskAi,
              ),
            ),
          ],
        ),
        SettingsGroup(
          title: 'Service',
          children: [
            for (final each in AiService.values)
              SettingsRow(
                title: '${each.assistant}, from ${each.company}',
                control: SettingsButton(
                  label: each == service ? 'In use' : 'Use',
                  onPressed: each == service
                      ? null
                      : () {
                          settings.setAskService(each);
                          _model.clear();
                          setState(() => _keyProblem = null);
                        },
                ),
              ),
          ],
        ),
        SettingsGroup(
          title: '$company key',
          children: [
            if (key != null)
              SettingsRow(
                title: 'Key saved',
                detail:
                    'Ends in ${key.length > 4 ? key.substring(key.length - 4) : key}. '
                    'Kept in $_store on this computer alone, never in '
                    'Watson\'s files.',
                note: _keyProblem,
                control: SettingsButton(
                  label: 'Remove key',
                  onPressed: _saving ? null : () => _keep(service, null),
                ),
              )
            else ...[
              SettingsRow(
                title: 'Key',
                detail:
                    'Kept in $_store on this computer alone, never in '
                    'Watson\'s files, nor carried to other computers.',
                note: _keyProblem,
                control: SettingsButton(
                  label: 'Get a key',
                  onPressed: () =>
                      ref.read(openerProvider).open(service.keyPage),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 11),
                child: Row(
                  children: [
                    Expanded(
                      child: SettingsInput(
                        controller: _key,
                        hint: 'Paste your $company key',
                        mono: true,
                        obscure: true,
                        onSubmitted: () => _save(service),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SettingsButton(
                      label: 'Save',
                      onPressed: _saving ? null : () => _save(service),
                    ),
                  ],
                ),
              ),
            ],
            SettingsRow(
              title: 'Model',
              detail:
                  'Blank asks ${service.standardModel}, $company\'s own '
                  'small, quick model.',
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 11),
              child: SettingsInput(
                controller: _model,
                hint: service.standardModel,
                mono: true,
                onChanged: settings.setAskModel,
              ),
            ),
          ],
        ),
        SettingsGroup(
          title: 'What is sent',
          children: [
            SettingsRow(
              title: 'Only the question',
              detail:
                  'What you type after $keyword, with a short instruction '
                  'to answer briefly. Nothing is sent as you type: each '
                  'Enter sends one question.',
            ),
            SettingsRow(
              title: 'Your account',
              detail:
                  '$company bills your account for each answer, and its '
                  'own rules on what it keeps apply.',
            ),
          ],
        ),
      ],
    );
  }
}
