import 'dart:convert';
import 'dart:io';

/// Persisted install metadata written into the install destination directory.
///
/// Records what was installed so a later update can detect config changes and
/// so uninstall knows where things live. Read via [tryParse]; callers own
/// logging when it fails.
class InstallState {
  /// File name of the state file inside the install dest dir.
  static const String fileName = '.flutter_desktop_installer.json';

  /// Current schema version. Bumped only on a breaking JSON shape change.
  static const int schemaVersion = 1;

  /// The app display name.
  final String appName;

  /// Binary/executable name inside the installed bundle.
  final String binaryName;

  /// Resolved icon path or name; null when the app has no icon.
  final String? icon;

  /// Absolute destination directory of the installed bundle.
  final String destDir;

  /// Launcher directory; Linux-only, null elsewhere.
  final String? launcherDir;

  /// Launcher file name; Linux-only, null elsewhere.
  final String? launcherName;

  /// Package version installed.
  final String packageVersion;

  /// ISO-8601 install time.
  final String installedAt;

  /// Creates an [InstallState].
  const InstallState({
    required this.appName,
    required this.binaryName,
    this.icon,
    required this.destDir,
    this.launcherDir,
    this.launcherName,
    required this.packageVersion,
    required this.installedAt,
  });

  /// Serializes this state to a JSON map.
  Map<String, Object?> toJson() => {
        'schemaVersion': schemaVersion,
        'appName': appName,
        'binaryName': binaryName,
        'icon': icon,
        'destDir': destDir,
        'launcherDir': launcherDir,
        'launcherName': launcherName,
        'packageVersion': packageVersion,
        'installedAt': installedAt,
      };

  /// Builds a state from a JSON map. Assumes [map] came from a valid,
  /// schema-compatible file (see [tryParse]).
  factory InstallState.fromJson(Map<String, Object?> map) => InstallState(
        appName: map['appName'] as String,
        binaryName: map['binaryName'] as String,
        icon: map['icon'] as String?,
        destDir: map['destDir'] as String,
        launcherDir: map['launcherDir'] as String?,
        launcherName: map['launcherName'] as String?,
        packageVersion: map['packageVersion'] as String,
        installedAt: map['installedAt'] as String,
      );

  /// Reads and parses the state file at [file], returning null when it is
  /// missing, its JSON is corrupt, or its schema is newer than this version
  /// (so we never clobber unknown future state).
  static InstallState? tryParse(File file) {
    if (!file.existsSync()) return null;
    final Object? decoded;
    try {
      decoded = jsonDecode(file.readAsStringSync());
    } catch (_) {
      return null;
    }
    if (decoded is! Map<String, Object?>) return null;
    final version = decoded['schemaVersion'];
    if (version is! int || version > schemaVersion) return null;
    try {
      return InstallState.fromJson(decoded);
    } on TypeError {
      // A schema-1 file with a wrong-typed field (e.g. a number in a String
      // slot) throws from fromJson's unchecked casts; treat it like any other
      // corrupt state so the caller warns and proceeds instead of crashing.
      return null;
    } on FormatException {
      return null;
    }
  }
}
