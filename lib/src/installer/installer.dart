import 'dart:io';

import 'package:path/path.dart' as p;

import '../reporting/logger.dart';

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

  /// Directory where the `.desktop` launcher is written.
  final String launcherDir;

  /// Launcher file name, e.g. `<appName>.desktop`.
  final String launcherName;

  /// Creates an [InstallInput].
  InstallInput({
    required this.bundlePath,
    required this.appName,
    this.binaryName,
    this.icon,
    required this.destDir,
    required this.launcherDir,
    required this.launcherName,
  });
}

/// Result of a local install operation.
class InstallResult {
  /// Final destination directory of the installed bundle.
  final String destDir;

  /// Path to the written `.desktop` launcher file.
  final String launcherPath;

  /// Whether the destination already existed before install (i.e. an update).
  final bool wasUpdated;

  /// Creates an [InstallResult].
  InstallResult({
    required this.destDir,
    required this.launcherPath,
    required this.wasUpdated,
  });
}

/// Abstract contract for a desktop installer backend.
abstract class DesktopInstaller {
  /// Returns whether the app is already installed locally.
  Future<bool> isInstalled();

  /// Installs the bundle into the local location.
  Future<InstallResult> install(InstallInput input);

  /// Removes the local install.
  Future<void> uninstall();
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

  Future<void> _copyDirectory(Directory source, Directory dest) async {
    if (!dest.existsSync()) {
      dest.createSync(recursive: true);
    }
    // followLinks: false so symlinks are copied as symlinks, not traversed.
    for (final entity in source.listSync(recursive: true, followLinks: false)) {
      final relative = p.relative(entity.path, from: source.path);
      final target = p.join(dest.path, relative);
      if (entity is Link) {
        // Recreate the symlink pointing at the same target.
        Link(target).createSync(entity.targetSync(), recursive: true);
      } else if (entity is Directory) {
        Directory(target).createSync(recursive: true);
      } else if (entity is File) {
        final parent = Directory(p.dirname(target));
        if (!parent.existsSync()) {
          parent.createSync(recursive: true);
        }
        await entity.copy(target);
      }
    }
  }

  /// Rejects paths that are dangerous to copy over or delete: empty, `/`,
  /// `$HOME`, the current working directory, or (on Windows) a drive root
  /// such as `C:\`.
  static void _guardDestPath(String path) {
    final trimmed = path.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('refusing to use empty destination path');
    }
    final resolved = p.normalize(p.absolute(trimmed));
    final home = Platform.environment['HOME'];
    final dangerous = <String>{
      '/',
      if (home != null && home.trim().isNotEmpty)
        p.normalize(p.absolute(home.trim())),
      p.normalize(p.absolute(Directory.current.path)),
    };
    if (Platform.isWindows) {
      // Drive roots (C:\, D:\, ...) are as dangerous as POSIX `/`.
      for (var code = 0x41; code <= 0x5A; code++) {
        dangerous.add(p.normalize('${String.fromCharCode(code)}:\\'));
      }
    }
    if (dangerous.contains(resolved)) {
      throw ArgumentError('refusing to use dangerous destination: $path');
    }
  }

  /// Removes leftover `<dest>.staging-*`/`<dest>.previous-*` directories in
  /// the destination's parent (best-effort; warns on failure).
  Future<void> _purgeStaleDirs(String destDir) async {
    final parent = Directory(p.dirname(p.normalize(p.absolute(destDir))));
    if (!parent.existsSync()) return;
    for (final entity in parent.listSync()) {
      if (entity is! Directory) continue;
      final base = p.basename(entity.path);
      if (!base.contains('.staging-') && !base.contains('.previous-')) {
        continue;
      }
      try {
        await entity.delete(recursive: true);
      } catch (e) {
        _logger.warning('Failed to purge stale directory ${entity.path}: $e');
      }
    }
  }

  @override
  Future<bool> isInstalled({
    String? destDir,
    String? launcherDir,
    String? launcherName,
  }) async {
    final input = _lastInput;
    final resolvedDest =
        destDir ?? (input != null ? input.destDir : _defaultDestDir.path);
    final resolvedLauncherDir = launcherDir ??
        (input != null ? input.launcherDir : defaultLauncherDir.path);
    final resolvedLauncherName = launcherName ??
        (input != null ? input.launcherName : '$appName.desktop');
    final dest = await Directory(resolvedDest).exists();
    final launcher =
        await File('$resolvedLauncherDir/$resolvedLauncherName').exists();
    return dest && launcher;
  }

  @override
  Future<InstallResult> install(InstallInput input) async {
    _guardDestPath(input.destDir);
    final dest = Directory(input.destDir);
    final wasUpdated = await dest.exists();
    _logger.info('Installing ${input.appName} into ${input.destDir}');
    await _purgeStaleDirs(input.destDir);

    // Copy into a sibling staging directory first: the existing install is
    // only replaced once the copy has fully succeeded, so a failed copy
    // never destroys a working install.
    final token = '$pid-${DateTime.now().microsecondsSinceEpoch}';
    final staging = Directory('${input.destDir}.staging-$token');
    final launcherFile = File('${input.launcherDir}/${input.launcherName}');
    if (staging.existsSync()) {
      await staging.delete(recursive: true);
    }
    try {
      await _copyDirectory(Directory(input.bundlePath), staging);

      final launcherDir = Directory(input.launcherDir);
      if (!launcherDir.existsSync()) {
        launcherDir.createSync(recursive: true);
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

      // Swap: move the old dest aside, put staging in place. Only a failed
      // rename is rolled back; removing the old copy afterwards is
      // best-effort (a failure there must not break a good install).
      Directory? previous;
      if (dest.existsSync()) {
        previous = Directory('${input.destDir}.previous-$token');
        await dest.rename(previous.path);
      }
      try {
        await staging.rename(input.destDir);
      } catch (_) {
        if (previous != null) {
          try {
            if (await previous.exists()) {
              await previous.rename(input.destDir);
            }
          } catch (restoreError) {
            _logger.warning(
                'Failed to restore previous install at ${previous.path}: '
                '$restoreError');
          }
        }
        rethrow;
      }
      if (previous != null) {
        try {
          await previous.delete(recursive: true);
        } catch (e) {
          _logger.warning('Failed to remove old install ${previous.path}: $e');
        }
      }
    } catch (_) {
      if (staging.existsSync()) {
        try {
          await staging.delete(recursive: true);
        } catch (e) {
          _logger.warning('Failed to clean up staging directory: $e');
        }
      }
      rethrow;
    }

    // Best-effort refresh of the desktop database.
    try {
      await Process.run(
        'update-desktop-database',
        [input.launcherDir],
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
    final resolvedLauncherDir = launcherDir ??
        (input != null ? input.launcherDir : defaultLauncherDir.path);
    final resolvedLauncherName = launcherName ??
        (input != null ? input.launcherName : '$appName.desktop');

    // Safety: never delete on an empty or dangerous path.
    if (resolvedLauncherDir.trim().isEmpty ||
        resolvedLauncherName.trim().isEmpty) {
      throw ArgumentError('uninstall: resolved paths must not be empty');
    }
    _guardDestPath(resolvedDest);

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

/// macOS installer backend (not implemented yet).
class MacOSInstaller implements DesktopInstaller {
  @override
  Future<bool> isInstalled() =>
      throw UnimplementedError('Linux-first: not implemented yet');

  @override
  Future<InstallResult> install(InstallInput input) =>
      throw UnimplementedError('Linux-first: not implemented yet');

  @override
  Future<void> uninstall() =>
      throw UnimplementedError('Linux-first: not implemented yet');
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
  Future<void> uninstall() =>
      throw UnimplementedError('Linux-first: not implemented yet');
}
