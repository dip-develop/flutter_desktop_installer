import 'dart:io';

import 'package:path/path.dart' as p;

import '../host/platform.dart';

/// Configuration model for the `flutter_desktop_installer:` section in
/// pubspec.yaml. The legacy `flutter_install:` key is still accepted (see
/// [fromYaml]).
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
  /// `flutter_desktop_installer` section, falling back to the legacy
  /// `flutter_install` section (deprecated; kept for backwards compatibility
  /// with pubspecs written before the package rename). Returns defaults when
  /// no section is present or the section is unparseable.
  static FlutterInstallConfig fromYaml(Map<String, dynamic> yaml) {
    try {
      // Prefer the current key; fall back to the legacy key only when the
      // new one is absent.
      final section = yaml['flutter_desktop_installer'] ??
          yaml['flutter_install']; // Deprecated legacy key.
      return fromConfigSection(section);
    } catch (_) {
      return defaults;
    }
  }

  /// Builds a config from a single `flutter_desktop_installer` section map.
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

  /// Resolves the install destination directory for [appName].
  ///
  /// Precedence: [installPath] > [dest] > platform default:
  /// - linux (default): `$HOME/.local/share/<installFolderName>` >
  ///   `$HOME/.local/share/<appName>`
  /// - macos: `$HOME/Applications/<appName>` (the `.app` suffix is added by
  ///   the macOS installer; see [MacOSInstaller])
  /// - windows: `%LOCALAPPDATA%/<installFolderName ?? appName>`, falling
  ///   back to `%USERPROFILE%/AppData/Local/<installFolderName ?? appName>`
  ///   when `LOCALAPPDATA` is unset/empty (and to `$HOME/AppData/Local/...`
  ///   as a last resort). Keep in sync with [defaultDestFor].
  ///
  /// [platform] selects the default layout and defaults to [PlatformKind.linux].
  /// [homeDir] overrides `$HOME` (useful in tests); it falls back to the
  /// `HOME` environment variable, then `'.'`.
  String resolveDest({
    String? homeDir,
    required String appName,
    PlatformKind? platform,
  }) {
    if (installPath != null) return installPath!;
    if (dest != null) return dest!;
    final home = _home(homeDir);
    switch (platform ?? PlatformKind.linux) {
      case PlatformKind.macos:
        return p.join(home, 'Applications', appName);
      case PlatformKind.linux:
        final shareDir = p.join(home, '.local', 'share');
        if (installFolderName != null) {
          return p.join(shareDir, installFolderName!);
        }
        return p.join(shareDir, appName);
      case PlatformKind.windows:
        // Keep in sync with defaultDestFor() in host/platform.dart.
        final env = Platform.environment;
        final localAppData = env['LOCALAPPDATA'];
        final userProfile = env['USERPROFILE'];
        final base = localAppData != null && localAppData.isNotEmpty
            ? localAppData
            : (userProfile != null && userProfile.isNotEmpty
                ? p.join(userProfile, 'AppData', 'Local')
                : p.join(home, 'AppData', 'Local'));
        return p.join(base, installFolderName ?? appName);
    }
  }

  /// Resolves the directory that holds `.desktop` launchers:
  /// `$HOME/.local/share/applications`. Shared by install and uninstall so
  /// both agree on where the launcher lives.
  String resolveLauncherDir({String? homeDir}) =>
      p.join(_home(homeDir), '.local', 'share', 'applications');

  static String _home(String? homeDir) =>
      homeDir ?? Platform.environment['HOME'] ?? '.';

  @override
  String toString() =>
      'FlutterInstallConfig(appName: $appName, icon: $icon, dest: $dest, '
      'installFolderName: $installFolderName, installPath: $installPath)';
}
