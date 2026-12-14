import 'dart:io';

import 'package:path/path.dart' as p;

import '../host/platform.dart';

/// Launches an installed app. Injectable so tests can record the command
/// instead of spawning a real process.
typedef AppLauncher = Future<void> Function(
    String executable, List<String> args);

/// Resolves the command that launches an installed app for [platform].
///
/// - macOS: `open <destDir>` — [destDir] is the `.app` bundle path.
/// - linux: run `destDir/binaryName` directly (the runnable binary; the
///   `.desktop` file is only a launcher entry, not the executable).
/// - windows: `destDir/<binaryName>.exe` when [binaryName] is given; otherwise
///   fall back to the first `*.exe` in [destDir] (mirrors
///   `WindowsInstaller._findExecutable`), defaulting to `destDir/app.exe`.
///
/// Never throws: a missing executable degrades to the platform-default path so
/// a launch failure can be reported without failing the install.
(String, List<String>) resolveLaunchCommand({
  required PlatformKind platform,
  required String destDir,
  String? binaryName,
}) {
  switch (platform) {
    case PlatformKind.macos:
      return ('open', [destDir]);
    case PlatformKind.linux:
      return (p.join(destDir, binaryName ?? 'app'), const []);
    case PlatformKind.windows:
      final exe = _resolveWindowsExe(destDir, binaryName);
      return (exe, const []);
  }
}

String _resolveWindowsExe(String destDir, String? binaryName) {
  if (binaryName != null) {
    return p.join(destDir, '$binaryName.exe');
  }
  final dir = Directory(destDir);
  final List<String> candidates = [];
  if (dir.existsSync()) {
    for (final entity in dir.listSync()) {
      if (entity is File && p.extension(entity.path) == '.exe') {
        candidates.add(entity.path);
      }
    }
    candidates.sort();
  }
  return candidates.isNotEmpty ? candidates.first : p.join(destDir, 'app.exe');
}

/// Real launcher: starts [executable] detached and returns. Best-effort — a
/// failure to spawn is swallowed so it never propagates to the caller.
Future<void> defaultLaunch(String executable, List<String> args) async {
  try {
    await Process.start(executable, args, mode: ProcessStartMode.detached);
  } catch (_) {
    // Launching is best-effort; a missing/broken executable must not surface.
  }
}

/// Default [AppLauncher] used when none is injected.
final AppLauncher defaultAppLauncher = defaultLaunch;
