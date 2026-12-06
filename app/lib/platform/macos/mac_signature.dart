import 'dart:io';

/// The Apple team that signed the app at [bundle], when macOS finds
/// the signature whole; null when it is unsigned, signed by nobody in
/// particular, or has been changed since.
Future<String?> macTeamOf(String bundle) async {
  try {
    final whole = await Process.run('/usr/bin/codesign', [
      '--verify',
      '--deep',
      '--strict',
      bundle,
    ]);
    if (whole.exitCode != 0) return null;
    // What it is signed with is printed as errors are.
    final signed = await Process.run('/usr/bin/codesign', [
      '--display',
      '--verbose=2',
      bundle,
    ]);
    if (signed.exitCode != 0) return null;
    return macTeamIn('${signed.stderr}');
  } on ProcessException {
    return null;
  }
}

/// The team named in what `codesign --display` [printed].
String? macTeamIn(String printed) {
  final team = RegExp(
    r'^TeamIdentifier=([A-Z0-9]{10})$',
    multiLine: true,
  ).firstMatch(printed);
  return team?[1];
}
