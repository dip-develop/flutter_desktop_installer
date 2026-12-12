import '../config/schema.dart';

/// Current schema version understood by this package. [InstallManifest.fromJson]
/// rejects manifests carrying a newer version so we never mis-read a format we
/// don't understand.
const int manifestSchemaVersion = 1;

/// Metadata describing a packaged install payload. Serialized to `manifest.json`
/// at the archive root; rehydrated on the installing side to rebuild a
/// [FlutterInstallConfig] and to validate the payload matches the host.
class InstallManifest {
  /// Creates a manifest. [platform] is one of `linux`/`macos`/`windows` and
  /// [buildMode] one of `release`/`debug`/`profile`.
  const InstallManifest({
    this.schemaVersion = manifestSchemaVersion,
    required this.appName,
    required this.binaryName,
    required this.platform,
    required this.buildMode,
    required this.buildTarget,
    required this.installerVersion,
    this.icon,
    this.installFolderName,
    this.installPath,
    this.dest,
  });

  final int schemaVersion;
  final String appName;
  final String binaryName;

  /// Embedded icon filename or relative path; null when no icon was packaged.
  final String? icon;
  final String platform;
  final String buildMode;
  final String buildTarget;
  final String? installFolderName;
  final String? installPath;
  final String? dest;
  final String installerVersion;

  /// Serializes to a JSON map.
  Map<String, Object?> toJson() => {
        'schemaVersion': schemaVersion,
        'appName': appName,
        'binaryName': binaryName,
        'icon': icon,
        'platform': platform,
        'buildMode': buildMode,
        'buildTarget': buildTarget,
        'installFolderName': installFolderName,
        'installPath': installPath,
        'dest': dest,
        'installerVersion': installerVersion,
      };

  /// Rehydrates a manifest, rejecting unsupported/newer schema versions.
  factory InstallManifest.fromJson(Map<String, Object?> json) {
    final version = json['schemaVersion'];
    if (version is int && version > manifestSchemaVersion) {
      throw FormatException('unsupported manifest schemaVersion $version '
          '(expected <= $manifestSchemaVersion)');
    }
    return InstallManifest(
      schemaVersion: version is int ? version : manifestSchemaVersion,
      appName: json['appName'] as String,
      binaryName: json['binaryName'] as String,
      icon: json['icon'] as String?,
      platform: json['platform'] as String,
      buildMode: json['buildMode'] as String,
      buildTarget: json['buildTarget'] as String,
      installFolderName: json['installFolderName'] as String?,
      installPath: json['installPath'] as String?,
      dest: json['dest'] as String?,
      installerVersion: json['installerVersion'] as String,
    );
  }

  /// Rebuilds the install-side [FlutterInstallConfig]. The icon stays a manifest
  /// field only — [FlutterInstallConfig.icon] would be misinterpreted as a
  /// source icon path override, which the payload does not need.
  FlutterInstallConfig toConfig() => FlutterInstallConfig(
        appName: appName,
        installFolderName: installFolderName,
        installPath: installPath,
        dest: dest,
      );
}
