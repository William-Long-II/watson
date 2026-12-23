/// Password managers, by the names their programs go by on Windows,
/// macOS and Linux. Copies from them are not recorded unless the user
/// takes them off the list.
const usualUnrecordedApps = [
  '1Password',
  'Bitwarden',
  'Dashlane',
  'Enpass',
  'KeePass',
  'KeePassium',
  'KeePassXC',
  'Keeper Password Manager',
  'Keychain Access',
  'LastPass',
  'MacPass',
  'NordPass',
  'Passwords',
  'Proton Pass',
  'RoboForm',
  'RoboTaskBarIcon',
  'Seahorse',
  'Strongbox',
];

/// Whether a copy made in [app] is kept out of the history by [apps].
/// Case, spaces, dashes, a version at the end and a reverse-domain
/// prefix do not count, so "keeper-password-manager", "1Password 7" and
/// "org.keepassxc.KeePassXC" are found too.
bool isUnrecorded(Iterable<String> apps, String app) {
  final name = _plain(app);
  return name.isNotEmpty && apps.any((other) => _plain(other) == name);
}

/// [apps] without any a name before it already covers.
List<String> distinctApps(Iterable<String> apps) {
  final kept = <String>[];
  for (final app in apps) {
    if (app.trim().isNotEmpty && !isUnrecorded(kept, app)) kept.add(app);
  }
  return kept;
}

final _version = RegExp(r'[\d.\s]+$');
final _joins = RegExp(r'[\s_-]');

String _plain(String name) {
  final lower = name.toLowerCase();
  final bare = lower.replaceFirst(_version, '');
  // A name that is all digits keeps them.
  final named = bare.isEmpty ? lower : bare;
  return named.substring(named.lastIndexOf('.') + 1).replaceAll(_joins, '');
}
