/// Password managers, by the names their programs go by on Windows,
/// macOS and Linux. Copies from them are not recorded unless the user
/// takes them off the list.
const usualUnrecordedApps = [
  '1Password',
  'Bitwarden',
  'Dashlane',
  'Enpass',
  'KeePass',
  'KeePassXC',
  'Keeper Password Manager',
  'Keychain Access',
  'LastPass',
  'NordPass',
  'Passwords',
  'Proton Pass',
  'RoboForm',
];

/// Whether a copy made in [app] is kept out of the history by [apps].
/// Case, spaces and a version at the end do not count, so
/// "keeperpasswordmanager" and "1Password 7" are found too.
bool isUnrecorded(List<String> apps, String app) {
  final name = _plain(app);
  return name.isNotEmpty && apps.any((other) => _plain(other) == name);
}

final _version = RegExp(r'[\d.]+$');

String _plain(String name) {
  final bare = name.toLowerCase().replaceAll(' ', '');
  final cut = bare.replaceFirst(_version, '');
  // A name that is all digits keeps them.
  return cut.isEmpty ? bare : cut;
}
