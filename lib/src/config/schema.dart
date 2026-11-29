/// Configuration model for the `flutter_install:` section in pubspec.yaml.
class FlutterInstallConfig {
  /// Optional human-readable app name override.
  final String? appName;

  /// Optional icon path override.
  final String? icon;

  /// Optional destination placeholder.
  final String? dest;

  /// Name of the install folder (relative to the install base).
  final String? installFolderName;

  /// Full destination override (absolute path). Wins over [dest]/[installFolderName].
  final String? installPath;

  /// Creates a [FlutterInstallConfig] with the given fields (all optional).
  const FlutterInstallConfig({
    this.appName,
    this.icon,
    this.dest,
    this.installFolderName,
    this.installPath,
  });

  /// Returns a [FlutterInstallConfig] with all default (unset) fields.
  static FlutterInstallConfig get defaults => const FlutterInstallConfig();

  /// Builds a config from a full YAML document map: reads the
  /// `flutter_install` section. Returns defaults when the section is absent
  /// or unparseable.
  static FlutterInstallConfig fromYaml(Map<String, dynamic> yaml) {
    try {
      return fromConfigSection(yaml['flutter_install']);
    } catch (_) {
      return defaults;
    }
  }

  /// Builds a config from a single `flutter_install` section map.
  ///
  /// Pure: no file IO. Returns defaults for missing or malformed values.
  static FlutterInstallConfig fromConfigSection(dynamic section) {
    if (section is! Map) return defaults;
    return FlutterInstallConfig(
      appName: _asString(section['appName']),
      icon: _asString(section['icon']),
      dest: _asString(section['dest']),
      installFolderName: _asString(section['installFolderName']),
      installPath: _asString(section['installPath']),
    );
  }

  static String? _asString(dynamic value) {
    if (value == null) return null;
    final s = value.toString().trim();
    return s.isEmpty ? null : s;
  }

  @override
  String toString() =>
      'FlutterInstallConfig(appName: $appName, icon: $icon, dest: $dest, '
      'installFolderName: $installFolderName, installPath: $installPath)';
}
