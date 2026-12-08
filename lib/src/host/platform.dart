import 'dart:io';

/// Supported desktop operating systems.
enum PlatformKind {
  linux,
  macos,
  windows;

  /// Detects the host platform from `Platform.operatingSystem`.
  static PlatformKind current() => forOperatingSystem(Platform.operatingSystem);

  /// Maps an operating-system identifier to a [PlatformKind].
  ///
  /// Throws [UnsupportedError] for unrecognized values.
  static PlatformKind forOperatingSystem(String os) {
    switch (os) {
      case 'linux':
        return PlatformKind.linux;
      case 'macos':
        return PlatformKind.macos;
      case 'windows':
        return PlatformKind.windows;
      default:
        throw UnsupportedError('unsupported platform: $os');
    }
  }
}

/// Default local install destination for [kind].
///
/// - linux: `$HOME/.local/share/<appName>`
/// - macos: `$HOME/Applications/<appName>.app`
/// - windows: `%LOCALAPPDATA%/<appName>`
///   (fallback `%USERPROFILE%/AppData/Local/<appName>`, then
///   `$HOME/AppData/Local/<appName>`)
///
/// Keep in sync with `FlutterInstallConfig.resolveDest` in
/// `config/schema.dart` (which additionally honours `installFolderName`).
String defaultDestFor(PlatformKind kind, String appName) {
  switch (kind) {
    case PlatformKind.linux:
      final home = Platform.environment['HOME'] ?? '~';
      return '$home/.local/share/$appName';
    case PlatformKind.macos:
      final home = Platform.environment['HOME'] ?? '~';
      return '$home/Applications/$appName.app';
    case PlatformKind.windows:
      final env = Platform.environment;
      final localAppData = env['LOCALAPPDATA'];
      final userProfile = env['USERPROFILE'];
      final home = env['HOME'] ?? '~';
      final base = localAppData != null && localAppData.isNotEmpty
          ? localAppData
          : (userProfile != null && userProfile.isNotEmpty
              ? '$userProfile/AppData/Local'
              : '$home/AppData/Local');
      return '$base/$appName';
  }
}

extension PlatformKindX on PlatformKind {
  /// Target passed to `flutter build <target>`.
  String get buildTarget {
    switch (this) {
      case PlatformKind.linux:
        return 'linux';
      case PlatformKind.macos:
        return 'macos';
      case PlatformKind.windows:
        return 'windows';
    }
  }
}
