import 'dart:io';

import 'package:path/path.dart' as p;

import '../reporting/logger.dart';

/// Time-throttled progress counter for the copy phase. Counts files and
/// bytes as [tick] is called, emitting at most one `'  copying…'` line to
/// [_sink] per [interval]. [done] forces a final line (or none when nothing
/// was copied). The emitted line is a fixed string so it is easy to test.
class CopyProgress {
  /// Creates a progress counter writing to [_sink], throttled to one line
  /// per [interval].
  CopyProgress(this._sink, {this.interval = const Duration(milliseconds: 500)});

  final StringSink _sink;

  /// Minimum time between two emitted lines.
  final Duration interval;

  /// Number of files copied so far.
  int files = 0;

  /// Total bytes copied so far.
  int bytes = 0;

  DateTime? _lastEmit;

  /// Records one copied entity and emits a line when the throttle allows.
  void tick(File entity) {
    files++;
    bytes += entity.lengthSync();
    final now = DateTime.now();
    final last = _lastEmit;
    if (last != null && now.difference(last) < interval) return;
    _lastEmit = now;
    _sink.writeln('  copying… $files files / ${_mb()} MB');
  }

  /// Forces a final progress line; emits nothing when no file was copied.
  void done() {
    if (files == 0) return;
    _sink.writeln('  copying… $files files / ${_mb()} MB');
  }

  String _mb() => (bytes / (1024 * 1024)).toStringAsFixed(1);
}

/// Recursively copies [source] into [dest].
///
/// Symlinks are recreated as symlinks pointing at the same target
/// (never traversed). Directories are created as needed. When [progress] is
/// given, it is [CopyProgress.tick]'d for each file after it is copied.
Future<void> copyDirectory(
  Directory source,
  Directory dest, {
  CopyProgress? progress,
}) async {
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
      progress?.tick(entity);
    }
  }
}

/// Rejects paths that are dangerous to copy over or delete: empty, `/`,
/// `$HOME`, the current working directory, or (on Windows) a drive root
/// such as `C:\`, `%USERPROFILE%`, `%LOCALAPPDATA%`, `%APPDATA%`, `%WINDIR%`
/// or a program-files directory. Comparison is case-insensitive on Windows.
///
/// Throws [ArgumentError] when [path] is dangerous.
void guardDestPath(String path) {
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
    // Windows user profile, app data and system directories are as
    // dangerous as POSIX `$HOME` (env vars are null on POSIX hosts → no
    // change there).
    for (final key in const [
      'USERPROFILE',
      'LOCALAPPDATA',
      'APPDATA',
      'WINDIR',
      'SystemRoot',
      'ProgramFiles',
      'ProgramFiles(x86)',
    ]) {
      final value = Platform.environment[key];
      if (value != null && value.trim().isNotEmpty) {
        dangerous.add(p.normalize(p.absolute(value.trim())));
      }
    }
  }
  // Windows paths are case-insensitive: compare case-folded so e.g.
  // `c:\users\bob` cannot slip past a dangerous `C:\Users\Bob`.
  String fold(String value) => Platform.isWindows ? value.toLowerCase() : value;
  if (dangerous.map(fold).contains(fold(resolved))) {
    throw ArgumentError('refusing to use dangerous destination: $path');
  }
}

/// Removes leftover `<destDir>.staging-*`/`<destDir>.previous-*` directories
/// in the destination's parent (best-effort; warns via [logger] on failure).
Future<void> purgeStaleDirs(String destDir, AppLogger logger) async {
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
      logger.warning('Failed to purge stale directory ${entity.path}: $e');
    }
  }
}

/// Installs [bundlePath] at [destDir] with a staging copy and an atomic swap.
///
/// The bundle is first copied into a sibling `<destDir>.staging-<token>`
/// directory; [finalize] then runs against the staging directory (platform
/// specific post-copy work, e.g. writing a launcher or an icon). Only once
/// everything succeeded is the old destination moved aside
/// (`<destDir>.previous-<token>`) and the staging directory renamed into
/// place — so a failed install never destroys a working one. A failed swap
/// rolls the previous destination back; removing it afterwards is
/// best-effort. On any failure the staging directory is cleaned up.
///
/// Throws whatever the copy/finalize/swap throws (after cleanup); dangerous
/// destinations are rejected with an [ArgumentError] via [guardDestPath].
Future<void> stageAndSwap({
  required String bundlePath,
  required String destDir,
  required AppLogger logger,
  Future<void> Function(String stagingPath)? finalize,
  CopyProgress? progress,
}) async {
  guardDestPath(destDir);
  final dest = Directory(destDir);
  await purgeStaleDirs(destDir, logger);

  final token = '$pid-${DateTime.now().microsecondsSinceEpoch}';
  final staging = Directory('$destDir.staging-$token');
  if (staging.existsSync()) {
    await staging.delete(recursive: true);
  }
  try {
    await copyDirectory(Directory(bundlePath), staging, progress: progress);
    progress?.done();
    if (finalize != null) {
      await finalize(staging.path);
    }

    // Swap: move the old dest aside, put staging in place. Only a failed
    // rename is rolled back; removing the old copy afterwards is
    // best-effort (a failure there must not break a good install).
    Directory? previous;
    if (dest.existsSync()) {
      previous = Directory('$destDir.previous-$token');
      await dest.rename(previous.path);
    }
    try {
      await staging.rename(destDir);
    } catch (_) {
      if (previous != null) {
        try {
          if (await previous.exists()) {
            await previous.rename(destDir);
          }
        } catch (restoreError) {
          logger.warning('Failed to restore previous install at '
              '${previous.path}: $restoreError');
        }
      }
      rethrow;
    }
    if (previous != null) {
      try {
        await previous.delete(recursive: true);
      } catch (e) {
        logger.warning('Failed to remove old install ${previous.path}: $e');
      }
    }
  } catch (_) {
    if (staging.existsSync()) {
      try {
        await staging.delete(recursive: true);
      } catch (e) {
        logger.warning('Failed to clean up staging directory: $e');
      }
    }
    rethrow;
  }
}
