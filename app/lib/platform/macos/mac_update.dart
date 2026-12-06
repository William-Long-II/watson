import 'dart:io';

import '../platform.dart';
import 'mac_signature.dart';

/// The app bundle [executable] runs from, such as
/// `/Applications/watson.app`; null when it is not inside one.
String? macBundleOf(String executable) {
  const inside = '.app/Contents/MacOS/';
  final at = executable.lastIndexOf(inside);
  return at < 0 ? null : executable.substring(0, at + 4);
}

/// Waits for Watson to close, puts the new app where the old one was
/// and opens it. Should the new one not go in, the old one is put back.
const _replace = r'''
pid=$1; new=$2; app=$3; staging=$4; reopen=$5
tries=0
while kill -0 "$pid" 2>/dev/null && [ "$tries" -lt 100 ]; do
  sleep 0.2
  tries=$((tries + 1))
done
kill -0 "$pid" 2>/dev/null && kill -9 "$pid" 2>/dev/null && sleep 0.5
if mv "$app" "$staging/old.app"; then
  mv "$new" "$app" || mv "$staging/old.app" "$app"
fi
[ -n "$reopen" ] && /usr/bin/open "$app"
rm -rf "$staging"
''';

/// Replaces the app Watson runs from with the one in a downloaded zip.
///
/// When this copy is signed, the new app must be signed by the same
/// team: the hash the zip was checked against came from the same place
/// as the zip, and proves only that the two belong together.
class MacUpdateInstaller implements UpdateInstaller {
  MacUpdateInstaller({
    String? executable,
    int? appPid,
    this.reopen = true,
    this.teamOf = macTeamOf,
  }) : _executable = executable ?? Platform.resolvedExecutable,
       _pid = appPid ?? pid;

  final String _executable;
  final int _pid;

  /// The team that signed an app, or null when none did.
  final Future<String?> Function(String bundle) teamOf;

  /// Whether the new app is opened once it is in place.
  final bool reopen;

  @override
  Future<void> install(String path) async {
    final bundle = macBundleOf(_executable);
    if (bundle == null) {
      throw const UpdateFailure(
        'Watson is not running from an app, so there is nothing to replace.',
      );
    }
    // macOS runs a downloaded app that was never moved from a copy
    // that cannot be written to.
    if (bundle.contains('/AppTranslocation/')) {
      throw const UpdateFailure(
        'Move Watson into Applications, open it from there, and try again.',
      );
    }
    // Beside the app, so putting the new one in place is a rename.
    final parent = Directory(bundle).parent;
    final staging = Directory('${parent.path}/.watson-update-$_pid');
    try {
      if (staging.existsSync()) staging.deleteSync(recursive: true);
      staging.createSync();
    } on FileSystemException {
      throw UpdateFailure(
        'Watson cannot write to ${parent.path}. Move it somewhere it can, '
        'such as Applications, and try again.',
      );
    }
    try {
      final unpacked = await Process.run('/usr/bin/ditto', [
        '-x',
        '-k',
        path,
        staging.path,
      ]);
      final apps = [
        for (final entry in staging.listSync())
          if (entry is Directory && entry.path.endsWith('.app')) entry.path,
      ];
      if (unpacked.exitCode != 0 ||
          apps.length != 1 ||
          !Directory('${apps.single}/Contents/MacOS').existsSync()) {
        throw const UpdateFailure('The download could not be unpacked.');
      }
      // A copy nobody signed was built by hand, and has no one to match.
      final mine = await teamOf(bundle);
      if (mine != null && await teamOf(apps.single) != mine) {
        throw const UpdateFailure(
          'The download is not signed by the makers of this Watson, so it '
          'was not installed.',
        );
      }
      final script = File('${staging.path}/replace.sh')
        ..writeAsStringSync(_replace);
      await Process.start('/bin/sh', [
        script.path,
        '$_pid',
        apps.single,
        bundle,
        staging.path,
        reopen ? 'open' : '',
      ], mode: ProcessStartMode.detached);
    } on UpdateFailure {
      _discard(staging);
      rethrow;
    } on IOException {
      _discard(staging);
      throw const UpdateFailure('The update could not be started.');
    }
  }

  static void _discard(Directory staging) {
    try {
      staging.deleteSync(recursive: true);
    } on FileSystemException {
      // Left behind; the next update clears it.
    }
  }
}
