import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../host/platform.dart';
import '../installer/copy.dart';

/// A single entry in the install registry: where an app was installed and
/// when, keyed by [appName].
class InstalledApp {
  /// Creates an [InstalledApp].
  const InstalledApp({
    required this.appName,
    required this.destDir,
    required this.installedAt,
  });

  /// The app display name; also the registry key.
  final String appName;

  /// Absolute destination directory of the installed bundle.
  final String destDir;

  /// ISO-8601 install time.
  final String installedAt;

  /// Serializes this entry to a JSON map.
  Map<String, dynamic> toJson() => {
        'appName': appName,
        'destDir': destDir,
        'installedAt': installedAt,
      };

  /// Builds an entry from a JSON map.
  ///
  /// Throws [FormatException] when a required field is missing, so the
  /// tolerant registry reader can skip bad entries.
  factory InstalledApp.fromJson(Map<String, dynamic> json) {
    final appName = json['appName'];
    final destDir = json['destDir'];
    final installedAt = json['installedAt'];
    if (appName is! String || destDir is! String || installedAt is! String) {
      throw const FormatException('installed app entry is missing a field');
    }
    return InstalledApp(
      appName: appName,
      destDir: destDir,
      installedAt: installedAt,
    );
  }
}

/// Default per-user data directory where [AppRegistry] keeps `registry.json`
/// for [kind]. Mirrors `defaultDestFor`/`_defaultLocalAppDataDir` home lookup.
String defaultRegistryDirFor(PlatformKind kind) {
  final dir = switch (kind) {
    PlatformKind.linux =>
      '${Platform.environment['HOME'] ?? '~'}/.local/share/flutter_desktop_installer',
    PlatformKind.macos => p.join(Platform.environment['HOME'] ?? '~', 'Library',
        'Application Support', 'flutter_desktop_installer'),
    PlatformKind.windows => _windowsRegistryDir(),
  };
  try {
    guardDestPath(dir);
  } on ArgumentError {
    // A real subdir normally passes; ignore any edge-case rejection rather
    // than refusing to build a registry path.
  }
  return dir;
}

String _windowsRegistryDir() {
  final env = Platform.environment;
  final localAppData = env['LOCALAPPDATA'];
  if (localAppData != null && localAppData.isNotEmpty) {
    return p.join(localAppData, 'flutter_desktop_installer');
  }
  final userProfile = env['USERPROFILE'];
  if (userProfile != null && userProfile.isNotEmpty) {
    return p.join(userProfile, 'AppData', 'Local', 'flutter_desktop_installer');
  }
  return p.join(
      env['HOME'] ?? '.', 'AppData', 'Local', 'flutter_desktop_installer');
}

/// Tolerant JSON store of installed apps, keyed by app name, in a
/// platform-local per-user directory.
///
/// Reads tolerate a missing or corrupt file (returning an empty map) so a
/// bad registry never breaks install/uninstall; writes are atomic via a temp
/// file renamed into place.
class AppRegistry {
  /// Creates a registry backed by the directory [dir].
  AppRegistry(this.dir);

  /// The directory holding `registry.json`.
  final Directory dir;

  /// The registry file inside [dir].
  File get registryFile => File(p.join(dir.path, 'registry.json'));

  /// Loads all entries keyed by app name.
  ///
  /// Returns `{}` when the file is missing, its JSON is corrupt, or it is not
  /// a JSON object. Entries that fail to parse individually are skipped.
  Future<Map<String, InstalledApp>> load() async {
    final file = registryFile;
    if (!file.existsSync()) return {};
    final Object? decoded;
    try {
      decoded = jsonDecode(file.readAsStringSync());
    } catch (_) {
      return {};
    }
    if (decoded is! Map<String, dynamic>) return {};
    final result = <String, InstalledApp>{};
    for (final MapEntry(key: name, value: raw) in decoded.entries) {
      if (raw is! Map<String, dynamic>) continue;
      try {
        final app = InstalledApp.fromJson(raw);
        result[name] = app;
      } on FormatException {
        // Skip malformed entries; keep the rest.
      }
    }
    return result;
  }

  /// Inserts [app], replacing any existing entry with the same [appName].
  Future<void> upsert(InstalledApp app) async {
    final map = await load();
    map[app.appName] = app;
    await _write(map);
  }

  /// Removes the entry for [appName]; a missing key is a no-op.
  Future<void> remove(String appName) async {
    final map = await load();
    if (map.remove(appName) == null) return;
    await _write(map);
  }

  /// Returns all entries sorted by [InstalledApp.appName].
  Future<List<InstalledApp>> list() async {
    final map = await load();
    final apps = map.values.toList()
      ..sort((a, b) => a.appName.compareTo(b.appName));
    return apps;
  }

  /// Writes [map] atomically: to a temp file in the same dir, then renamed
  /// over the registry file (mirrors the staging-copy + atomic-swap idea).
  Future<void> _write(Map<String, InstalledApp> map) async {
    dir.createSync(recursive: true);
    final encoded = const JsonEncoder.withIndent('  ')
        .convert(map.map((key, value) => MapEntry(key, value.toJson())));
    final temp = File(p.join(dir.path, '.registry.json.tmp'));
    temp.writeAsStringSync(encoded);
    await temp.rename(registryFile.path);
  }
}
