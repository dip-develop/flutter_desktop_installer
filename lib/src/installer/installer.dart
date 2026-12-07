import 'dart:io';

import 'package:path/path.dart' as p;

import '../prerequisites/doctor.dart' show ProcessRunner, defaultRunner;
import '../reporting/logger.dart';
import 'copy.dart';

/// Inputs for installing a bundle locally.
class InstallInput {
  /// Absolute path to the built bundle directory to copy.
  final String bundlePath;

  /// Name of the app (display name; used for `Name=` in the launcher).
  final String appName;

  /// Binary/executable name inside the bundle (pubspec `name:`). When null,
  /// [appName] is used. `Exec=` points at this binary.
  final String? binaryName;

  /// Optional icon path or icon name.
  final String? icon;

  /// Destination directory for the installed bundle.
  final String destDir;

  /// Directory where the `.desktop` launcher is written. Linux installs
  /// require it; macOS installs ignore it (pass null).
  final String? launcherDir;

  /// Launcher file name, e.g. `<appName>.desktop`. Linux installs require
  /// it; macOS installs ignore it (pass null).
  final String? launcherName;

  /// Creates an [InstallInput].
  InstallInput({
    required this.bundlePath,
    required this.appName,
    this.binaryName,
    this.icon,
    required this.destDir,
    this.launcherDir,
    this.launcherName,
  });
}

/// Result of a local install operation.
class InstallResult {
  /// Final destination directory of the installed bundle.
  final String destDir;

  /// Path to the written `.desktop` launcher file (Linux; null elsewhere).
  final String? launcherPath;

  /// Whether the destination already existed before install (i.e. an update).
  final bool wasUpdated;

  /// Creates an [InstallResult].
  InstallResult({
    required this.destDir,
    this.launcherPath,
    required this.wasUpdated,
  });
}

/// Abstract contract for a desktop installer backend.
abstract class DesktopInstaller {
  /// Returns whether the app is already installed locally.
  Future<bool> isInstalled();

  /// Installs the bundle into the local location.
  Future<InstallResult> install(InstallInput input);

  /// Removes the local install. [destDir] overrides the destination resolved
  /// at install time (or the platform default) — the CLI passes the same
  /// destination that [install] used so both always agree.
  Future<void> uninstall({String? destDir});
}

/// Linux installer backend (XDG layout).
class LinuxInstaller implements DesktopInstaller {
  /// App name used for default install location checks.
  final String appName;

  /// Home directory; defaults to `$HOME`.
  final Directory homeDir;

  /// XDG data directory; defaults to `<homeDir>/.local/share`.
  final Directory shareDir;

  final AppLogger _logger;

  InstallInput? _lastInput;

  /// Creates a [LinuxInstaller].
  ///
  /// [homeDir] defaults to the `HOME` environment variable. [shareDir]
  /// defaults to `<homeDir>/.local/share`.
  LinuxInstaller({
    required this.appName,
    Directory? homeDir,
    Directory? shareDir,
    AppLogger? logger,
  })  : homeDir = homeDir ?? Directory(Platform.environment['HOME'] ?? '.'),
        shareDir = shareDir ??
            Directory(
                '${(homeDir ?? Directory(Platform.environment['HOME'] ?? '.')).path}/.local/share'),
        _logger = logger ?? AppLogger();

  /// Default launcher directory: `<shareDir>/applications`. Public so the
  /// CLI can write launchers wherever the installer will look for them
  /// (injectable `shareDir` in tests, `$HOME/.local/share` in production).
  Directory get defaultLauncherDir =>
      Directory('${shareDir.path}/applications');

  /// Destination directory used for default installs: `<shareDir>/<appName>`.
  Directory get _defaultDestDir => Directory('${shareDir.path}/$appName');

  @override
  Future<bool> isInstalled({
    String? destDir,
    String? launcherDir,
    String? launcherName,
  }) async {
    final input = _lastInput;
    final resolvedDest =
        destDir ?? (input != null ? input.destDir : _defaultDestDir.path);
    final resolvedLauncherDir =
        launcherDir ?? (input?.launcherDir ?? defaultLauncherDir.path);
    final resolvedLauncherName =
        launcherName ?? (input?.launcherName ?? '$appName.desktop');
    final dest = await Directory(resolvedDest).exists();
    final launcher =
        await File('$resolvedLauncherDir/$resolvedLauncherName').exists();
    return dest && launcher;
  }

  @override
  Future<InstallResult> install(InstallInput input) async {
    final launcherDir = input.launcherDir;
    final launcherName = input.launcherName;
    if (launcherDir == null || launcherName == null) {
      throw ArgumentError(
          'Linux install requires launcherDir and launcherName');
    }
    guardDestPath(input.destDir);
    final wasUpdated = await Directory(input.destDir).exists();
    _logger.info('Installing ${input.appName} into ${input.destDir}');

    final launcherFile = File('$launcherDir/$launcherName');
    await stageAndSwap(
      bundlePath: input.bundlePath,
      destDir: input.destDir,
      logger: _logger,
      finalize: (stagingPath) async {
        final dir = Directory(launcherDir);
        if (!dir.existsSync()) {
          dir.createSync(recursive: true);
        }
        final icon = _quote(input.icon ?? input.appName);
        final binaryName = input.binaryName ?? input.appName;
        final exec = _quote('${input.destDir}/$binaryName');
        await launcherFile.writeAsString('''
[Desktop Entry]
Type=Application
Name=${_quote(input.appName)}
Exec=$exec
Icon=$icon
Categories=Utility;
''');
        // .desktop launchers must be executable to be picked up by some
        // desktop environments (dart:io has no chmod API; best-effort).
        try {
          await Process.run('chmod', ['+x', launcherFile.path]);
        } catch (e) {
          _logger.warning('Failed to mark launcher executable: $e');
        }
      },
    );

    // Best-effort refresh of the desktop database.
    try {
      await Process.run(
        'update-desktop-database',
        [launcherDir],
      ).timeout(const Duration(seconds: 5));
    } catch (_) {
      // Ignore failure (e.g. tool missing).
    }

    _lastInput = input;
    _logger
        .info('Installed ${input.appName}; launcher at ${launcherFile.path}');
    return InstallResult(
      destDir: input.destDir,
      launcherPath: launcherFile.path,
      wasUpdated: wasUpdated,
    );
  }

  /// Quotes [value] for a .desktop key: embedded quotes/newlines are
  /// escaped, then the whole value is wrapped in double quotes.
  static String _quote(String value) {
    final escaped = value
        .replaceAll(r'\', r'\\')
        .replaceAll('"', r'\"')
        .replaceAll('\r', r'\r')
        .replaceAll('\n', r'\n');
    return '"$escaped"';
  }

  @override
  Future<void> uninstall({
    String? destDir,
    String? launcherDir,
    String? launcherName,
  }) async {
    final input = _lastInput;
    final resolvedDest =
        destDir ?? (input != null ? input.destDir : _defaultDestDir.path);
    final resolvedLauncherDir =
        launcherDir ?? (input?.launcherDir ?? defaultLauncherDir.path);
    final resolvedLauncherName =
        launcherName ?? (input?.launcherName ?? '$appName.desktop');

    // Safety: never delete on an empty or dangerous path.
    if (resolvedLauncherDir.trim().isEmpty ||
        resolvedLauncherName.trim().isEmpty) {
      throw ArgumentError('uninstall: resolved paths must not be empty');
    }
    guardDestPath(resolvedDest);

    final launcher = File('$resolvedLauncherDir/$resolvedLauncherName');
    final dest = Directory(resolvedDest);

    if (await launcher.exists()) {
      await launcher.delete();
    }
    if (await dest.exists()) {
      await dest.delete(recursive: true);
    }
    _logger.info('Uninstalled $appName');
  }
}

/// macOS installer backend: installs the built `.app` bundle into an
/// Applications directory (default `$HOME/Applications`), best-effort
/// registers it with Launch Services and sets the bundle icon.
///
/// [homeDir] and [applicationsDir] are injectable for tests; [runner]
/// (default [defaultRunner]) runs the external `lsregister`/`PlistBuddy`
/// helpers so tests can fake them.
class MacOSInstaller implements DesktopInstaller {
  /// App name used for default install location checks.
  final String appName;

  /// Home directory; defaults to `$HOME`.
  final Directory homeDir;

  /// Directory that holds installed `.app` bundles; defaults to
  /// `<homeDir>/Applications`.
  final Directory applicationsDir;

  final ProcessRunner _runner;

  final AppLogger _logger;

  InstallInput? _lastInput;

  /// Creates a [MacOSInstaller].
  MacOSInstaller({
    required this.appName,
    Directory? homeDir,
    Directory? applicationsDir,
    ProcessRunner? runner,
    AppLogger? logger,
  })  : homeDir = homeDir ?? Directory(Platform.environment['HOME'] ?? '.'),
        applicationsDir = applicationsDir ??
            Directory(
                '${(homeDir ?? Directory(Platform.environment['HOME'] ?? '.')).path}/Applications'),
        _runner = runner ?? defaultRunner,
        _logger = logger ?? AppLogger();

  /// App bundle path for [destDir]: appends the `.app` suffix when missing
  /// (e.g. `~/Applications/myapp` -> `~/Applications/myapp.app`).
  static String appBundlePath(String destDir) {
    final trimmed = destDir.trim();
    return trimmed.endsWith('.app') ? trimmed : '$trimmed.app';
  }

  /// Validates that [bundlePath] is an existing directory that looks like a
  /// macOS `.app` bundle (has `Contents/Info.plist`). Throws [ArgumentError]
  /// otherwise, before anything is copied or deleted.
  static void _validateAppBundle(String bundlePath) {
    final bundle = Directory(bundlePath);
    if (!bundle.existsSync() ||
        bundle.statSync().type != FileSystemEntityType.directory) {
      throw ArgumentError('bundle is not a directory: $bundlePath');
    }
    if (!File(p.join(bundlePath, 'Contents', 'Info.plist')).existsSync()) {
      throw ArgumentError(
          'bundle is not a macOS .app (missing Contents/Info.plist): '
          '$bundlePath');
    }
  }

  /// Destination directory used for default installs:
  /// `<applicationsDir>/<appName>.app`.
  String get _defaultDestDir => '${applicationsDir.path}/$appName.app';

  /// Best-effort Launch Services registration of the bundle at [appPath]:
  /// `lsregister -f` with a 5s timeout; warns on failure, never throws.
  Future<void> _registerApp(String appPath) async {
    try {
      await _runner(
        '/System/Library/Frameworks/CoreServices.framework/Frameworks/'
        'LaunchServices.framework/Support/lsregister',
        ['-f', appPath],
      ).timeout(const Duration(seconds: 5));
    } catch (e) {
      _logger.warning('Failed to register $appPath with Launch Services: $e');
    }
  }

  /// Best-effort Launch Services unregistration of the bundle at [appPath]
  /// (`lsregister -u`); warns on failure, never throws.
  Future<void> _unregisterApp(String appPath) async {
    try {
      await _runner(
        '/System/Library/Frameworks/CoreServices.framework/Frameworks/'
        'LaunchServices.framework/Support/lsregister',
        ['-u', appPath],
      ).timeout(const Duration(seconds: 5));
    } catch (e) {
      _logger.warning('Failed to unregister $appPath with Launch Services: $e');
    }
  }

  /// Copies [iconPath] into the bundle's `Contents/Resources` as
  /// `AppIcon.icns` and sets `CFBundleIconFile` via PlistBuddy. Both steps
  /// are best-effort: failures are logged as warnings, never thrown.
  Future<void> _applyIcon(String appPath, String iconPath) async {
    final iconFile = File(iconPath);
    if (!iconFile.existsSync()) {
      _logger.warning('Icon not found, skipping: $iconPath');
      return;
    }
    try {
      final resources = Directory('$appPath/Contents/Resources')
        ..createSync(recursive: true);
      await iconFile.copy('${resources.path}/AppIcon.icns');
    } catch (e) {
      _logger.warning('Failed to copy icon into $appPath: $e');
      return;
    }
    try {
      await _runner('/usr/libexec/PlistBuddy', [
        '-c',
        'Set :CFBundleIconFile AppIcon',
        '$appPath/Contents/Info.plist',
      ]).timeout(const Duration(seconds: 5));
    } catch (e) {
      _logger.warning('Failed to set CFBundleIconFile via PlistBuddy: $e');
    }
  }

  @override
  Future<bool> isInstalled({String? destDir}) async {
    final resolved = destDir ?? _lastInput?.destDir ?? _defaultDestDir;
    return Directory(appBundlePath(resolved)).exists();
  }

  @override
  Future<InstallResult> install(InstallInput input) async {
    _validateAppBundle(input.bundlePath);
    // Guard the raw destination before the `.app` suffix is appended, so
    // empty/dangerous values are rejected as given.
    guardDestPath(input.destDir);
    final appPath = appBundlePath(input.destDir);
    final wasUpdated = await Directory(appPath).exists();
    _logger.info('Installing ${input.appName} into $appPath');

    await stageAndSwap(
      bundlePath: input.bundlePath,
      destDir: appPath,
      logger: _logger,
      finalize: (stagingPath) async {
        final icon = input.icon;
        if (icon != null) {
          await _applyIcon(stagingPath, icon);
        }
      },
    );

    // Best-effort Launch Services registration of the final bundle.
    await _registerApp(appPath);

    _lastInput = input;
    _logger.info('Installed ${input.appName} at $appPath');
    return InstallResult(
      destDir: appPath,
      launcherPath: null,
      wasUpdated: wasUpdated,
    );
  }

  @override
  Future<void> uninstall({String? destDir}) async {
    final resolved = destDir ?? _lastInput?.destDir ?? _defaultDestDir;
    guardDestPath(resolved);
    final appPath = appBundlePath(resolved);
    guardDestPath(appPath);
    final app = Directory(appPath);
    if (await app.exists()) {
      // Unregister before deleting so Launch Services drops the entry.
      await _unregisterApp(appPath);
      await app.delete(recursive: true);
    }
    _logger.info('Uninstalled $appName');
  }
}

/// Windows installer backend (not implemented yet).
class WindowsInstaller implements DesktopInstaller {
  @override
  Future<bool> isInstalled() =>
      throw UnimplementedError('Linux-first: not implemented yet');

  @override
  Future<InstallResult> install(InstallInput input) =>
      throw UnimplementedError('Linux-first: not implemented yet');

  @override
  Future<void> uninstall({String? destDir}) =>
      throw UnimplementedError('Linux-first: not implemented yet');
}
