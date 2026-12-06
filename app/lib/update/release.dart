import 'dart:convert';

/// A version such as 2.1.0, to say which of two is newer.
class Version implements Comparable<Version> {
  const Version(this.major, this.minor, this.patch);

  final int major;
  final int minor;
  final int patch;

  /// Null unless [text] is three whole numbers with dots between, as
  /// in `2.1.0`. A `v` before them and a build after (`+4`) are let by.
  static Version? parse(String text) {
    final match = RegExp(r'^v?(\d{1,6})\.(\d{1,6})\.(\d{1,6})(\+\d+)?$')
        .firstMatch(text.trim());
    if (match == null) return null;
    return Version(
      int.parse(match[1]!),
      int.parse(match[2]!),
      int.parse(match[3]!),
    );
  }

  @override
  int compareTo(Version other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    return patch.compareTo(other.patch);
  }

  bool operator >(Version other) => compareTo(other) > 0;

  @override
  bool operator ==(Object other) => other is Version && compareTo(other) == 0;

  @override
  int get hashCode => Object.hash(major, minor, patch);

  @override
  String toString() => '$major.$minor.$patch';
}

/// A build of Watson that can be downloaded and installed.
class Release {
  const Release({
    required this.version,
    required this.url,
    required this.sha256,
    this.notes,
  });

  final Version version;

  /// Where the installer is.
  final String url;

  /// What the installer must hash to, in lower-case hex.
  final String sha256;

  /// A page that says what changed, if there is one.
  final String? notes;
}

/// The page of the newest release, for a release that names no page.
const releasePage = 'https://github.com/William-Long-II/watson/releases/latest';

/// Installers are taken from here and nowhere else, whatever the
/// manifest says.
const releaseDownloads =
    'https://github.com/William-Long-II/watson/releases/download/';

/// Reads the manifest a release is published with:
///
/// ```json
/// {"version": "2.1.0", "notes": "https://…",
///  "platforms": {"windows-x64": {"url": "https://…", "sha256": "…"}}}
/// ```
///
/// Null when it is not understood, has nothing for [platform], or
/// points somewhere other than under [downloads].
Release? releaseFrom(
  String manifest, {
  required String platform,
  String downloads = releaseDownloads,
}) {
  final Object? json;
  try {
    json = jsonDecode(manifest);
  } on FormatException {
    return null;
  }
  if (json is! Map) return null;
  final version = json['version'];
  final platforms = json['platforms'];
  if (version is! String || platforms is! Map) return null;
  final parsed = Version.parse(version);
  final build = platforms[platform];
  if (parsed == null || build is! Map) return null;
  final url = build['url'];
  final sha256 = build['sha256'];
  if (url is! String || sha256 is! String) return null;
  if (!url.startsWith(downloads) || url.contains('..')) return null;
  final hash = sha256.toLowerCase();
  if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) return null;
  final notes = json['notes'];
  return Release(
    version: parsed,
    url: url,
    sha256: hash,
    notes: notes is String && notes.startsWith('https://') ? notes : null,
  );
}
