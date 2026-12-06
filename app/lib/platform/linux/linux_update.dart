import 'dart:io';

import '../platform.dart';

/// Waits for Watson to close, puts the new folder where the old one
/// was and starts it. Should the new one not go in, the old one is put
/// back.
const _replace = r'''
pid=$1; new=$2; app=$3; staging=$4; reopen=$5
tries=0
while kill -0 "$pid" 2>/dev/null && [ "$tries" -lt 100 ]; do
  sleep 0.2
  tries=$((tries + 1))
done
kill -0 "$pid" 2>/dev/null && kill -9 "$pid" 2>/dev/null && sleep 0.5
if mv "$app" "$staging/old"; then
  mv "$new" "$app" || mv "$staging/old" "$app"
fi
if [ -n "$reopen" ]; then
  setsid "$app/watson" >/dev/null 2>&1 < /dev/null &
fi
rm -rf "$staging"
''';

/// Whether this copy was put in place by a package, which leaves a
/// file called `packaged` beside the program. Such a copy is replaced
/// by the package manager and not by Watson.
bool linuxPackaged({String? executable}) => File(
  '${File(executable ?? Platform.resolvedExecutable).parent.path}/packaged',
).existsSync();

/// Replaces the folder Watson runs from with the one in a downloaded
/// `.tar.gz`, which holds a single folder with `watson` in it.
class LinuxUpdateInstaller implements UpdateInstaller {
  LinuxUpdateInstaller({String? executable, int? appPid, this.reopen = true})
    : _executable = executable ?? Platform.resolvedExecutable,
      _pid = appPid ?? pid;

  final String _executable;
  final int _pid;

  /// Whether the new Watson is started once it is in place.
  final bool reopen;

  @override
  Future<void> install(String path) async {
    final bundle = File(_executable).parent;
    // Only a folder that is Watson's alone is replaced whole.
    if (!Directory('${bundle.path}/data/flutter_assets').existsSync() ||
        !Directory('${bundle.path}/lib').existsSync()) {
      throw const UpdateFailure(
        'Watson is not running from its own folder, so there is nothing '
        'to replace.',
      );
    }
    // Beside the folder, so putting the new one in place is a rename.
    final parent = bundle.parent;
    final staging = Directory('${parent.path}/.watson-update-$_pid');
    try {
      if (staging.existsSync()) staging.deleteSync(recursive: true);
      staging.createSync();
    } on FileSystemException {
      throw UpdateFailure(
        'Watson cannot write to ${parent.path}. Move its folder somewhere '
        'it can, such as your home folder, and try again.',
      );
    }
    try {
      final unpacked = await Process.run('tar', [
        '-xzf',
        path,
        '-C',
        staging.path,
      ]);
      final folders = [
        for (final entry in staging.listSync())
          if (entry is Directory) entry.path,
      ];
      if (unpacked.exitCode != 0 ||
          folders.length != 1 ||
          !File('${folders.single}/watson').existsSync()) {
        throw const UpdateFailure('The download could not be unpacked.');
      }
      final script = File('${staging.path}/replace.sh')
        ..writeAsStringSync(_replace);
      await Process.start('/bin/sh', [
        script.path,
        '$_pid',
        folders.single,
        bundle.path,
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
