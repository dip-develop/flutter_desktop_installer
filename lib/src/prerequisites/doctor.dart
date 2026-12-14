import 'dart:async';
import 'dart:io';

import '../host/platform.dart';
import '../version.dart';
import 'latest_version.dart';

/// Injectable runner for external processes.
///
/// Called as `runner('flutter', ['--version'])` — the executable is passed
/// separately from its arguments. [workingDirectory], when given, sets the
/// process working directory. Shared by [Doctor] and AppBuilder so both use
/// the same convention.
typedef ProcessRunner = Future<ProcessResult> Function(
  String executable,
  List<String> args, {
  String? workingDirectory,
});

/// A single prerequisite check result.
class DoctorCheck {
  /// Creates a check with [name], [ok] and [detail].
  DoctorCheck({
    required this.name,
    required this.ok,
    required this.detail,
  });

  /// Name of the check (e.g. `flutter`).
  final String name;

  /// Whether the check passed.
  final bool ok;

  /// Human-readable detail about the check outcome.
  final String detail;
}

/// Aggregate result of all doctor checks.
class DoctorReport {
  /// Creates a report from [checks].
  DoctorReport(this.checks, {this.updateHint});

  /// All checks that were run.
  final List<DoctorCheck> checks;

  /// Informational update hint when a newer package version is available;
  /// `null` when up to date or the version lookup was skipped/failed. Never
  /// affects [passed] or [exitCode].
  final String? updateHint;

  /// `true` if every check passed.
  bool get passed => checks.every((c) => c.ok);

  /// Process exit code: 0 if passed, otherwise 1.
  int get exitCode => passed ? 0 : 1;
}

/// Checks prerequisites such as the Flutter SDK and `flutter doctor`.
///
/// The check set depends on the target platform: Linux and Windows check
/// the Flutter SDK and `flutter doctor`. On Windows, `flutter doctor`
/// covers the VS 2022 "Desktop development with C++" toolchain, so there
/// are deliberately no PATH checks for CMake or Ninja — Flutter uses the
/// VS-bundled CMake/Ninja, not whatever is on PATH. macOS additionally
/// checks the native build toolchain (Xcode command line tools, CMake and
/// Ninja), which `flutter build macos` requires.
class Doctor {
  /// Creates a doctor. Optionally injects a [runner] for testing; defaults
  /// to [Process.run]. [latestVersionFetcher] injects the pub.dev version
  /// lookup; when null (the default) no lookup runs, keeping doctor hermetic.
  Doctor({ProcessRunner? runner, LatestVersionFetcher? latestVersionFetcher})
      : _runner = runner ?? defaultRunner,
        _latestVersionFetcher = latestVersionFetcher;

  final ProcessRunner _runner;
  final LatestVersionFetcher? _latestVersionFetcher;

  /// Runs all checks for [platform] and returns a [DoctorReport]. Never
  /// throws.
  ///
  /// [platform] defaults to the detected host platform; unrecognized hosts
  /// fall back to [PlatformKind.linux], matching the CLI's behavior before
  /// the platform gate.
  Future<DoctorReport> run({
    PlatformKind? platform,
    ProcessRunner? runner,
    LatestVersionFetcher? latestVersionFetcher,
  }) async {
    final effective = runner ?? _runner;
    final kind = platform ?? _detectHost();
    final checks = <DoctorCheck>[];
    checks.add(await _checkFlutter(effective));
    switch (kind) {
      case PlatformKind.macos:
        checks.add(await _checkXcodeSelect(effective));
        checks.add(await _checkVersionedTool(effective, 'cmake'));
        checks.add(await _checkVersionedTool(effective, 'ninja'));
      case PlatformKind.windows:
        // `flutter doctor` covers the VS 2022 "Desktop development with
        // C++" toolchain; no PATH cmake/ninja checks on Windows since
        // Flutter uses the VS-bundled CMake.
        checks.add(await _checkDoctor(effective));
      case PlatformKind.linux:
        checks.add(await _checkDoctor(effective));
    }
    return DoctorReport(checks,
        updateHint: await _updateHint(
          latestVersionFetcher ?? _latestVersionFetcher,
        ));
  }

  /// Resolves the update hint from [fetcher], or `null` when no fetcher is
  /// given (hermetic default). Runs only after checks are evaluated so a slow
  /// or failing lookup never blocks the report.
  Future<String?> _updateHint(LatestVersionFetcher? fetcher) async {
    if (fetcher == null) return null;
    final latest = await fetcher();
    return packageUpdateHint(
        currentVersion: packageVersion, latestVersion: latest);
  }

  /// Detected host platform, or [PlatformKind.linux] when unrecognized.
  static PlatformKind _detectHost() {
    try {
      return PlatformKind.current();
    } catch (_) {
      return PlatformKind.linux;
    }
  }

  Future<DoctorCheck> _checkFlutter(ProcessRunner runner) async {
    try {
      final result = await runner('flutter', ['--version']);
      final out =
          (result.stdout as String? ?? '') + (result.stderr as String? ?? '');
      final ok = result.exitCode == 0 && out.toLowerCase().contains('flutter');
      final detail = _parseVersion(out) ?? 'exit code ${result.exitCode}';
      return DoctorCheck(name: 'flutter', ok: ok, detail: detail);
    } catch (_) {
      return DoctorCheck(name: 'flutter', ok: false, detail: 'not found');
    }
  }

  Future<DoctorCheck> _checkDoctor(ProcessRunner runner) async {
    try {
      final result = await runner('flutter', ['doctor']);
      final out =
          (result.stdout as String? ?? '') + (result.stderr as String? ?? '');
      return DoctorCheck(
        name: 'flutter_doctor',
        ok: result.exitCode == 0,
        detail: 'exit code ${result.exitCode}, output length ${out.length}',
      );
    } catch (_) {
      return DoctorCheck(
          name: 'flutter_doctor', ok: false, detail: 'not found');
    }
  }

  /// Checks that the Xcode command line tools are installed
  /// (`xcode-select -p` prints the developer directory path).
  Future<DoctorCheck> _checkXcodeSelect(ProcessRunner runner) async {
    try {
      final result = await runner('xcode-select', ['-p']);
      final out = (result.stdout as String? ?? '').trim();
      final ok = result.exitCode == 0 && out.isNotEmpty;
      return DoctorCheck(
        name: 'xcode-select',
        ok: ok,
        detail: ok ? out : 'exit code ${result.exitCode}',
      );
    } catch (_) {
      return DoctorCheck(name: 'xcode-select', ok: false, detail: 'not found');
    }
  }

  /// Checks that [tool] is on the PATH and prints a version
  /// (`cmake --version`, `ninja --version`).
  Future<DoctorCheck> _checkVersionedTool(
      ProcessRunner runner, String tool) async {
    try {
      final result = await runner(tool, ['--version']);
      final out =
          ((result.stdout as String? ?? '') + (result.stderr as String? ?? ''))
              .trim();
      final ok = result.exitCode == 0 && out.isNotEmpty;
      final firstLine = out.isEmpty ? '' : out.split('\n').first.trim();
      return DoctorCheck(
        name: tool,
        ok: ok,
        detail: ok && firstLine.isNotEmpty
            ? firstLine
            : 'exit code ${result.exitCode}',
      );
    } catch (_) {
      return DoctorCheck(name: tool, ok: false, detail: 'not found');
    }
  }

  String? _parseVersion(String output) {
    final match = RegExp(r'Flutter\s+(\d+\.\d+\.\d+)', caseSensitive: false)
        .firstMatch(output);
    if (match == null) return null;
    final parts = match.group(1)!.split('.');
    return '${parts[0]}.${parts[1]}';
  }
}

Future<ProcessResult> defaultRunner(
  String executable,
  List<String> args, {
  String? workingDirectory,
}) {
  return Process.run(
    executable,
    args,
    workingDirectory: workingDirectory,
  );
}
