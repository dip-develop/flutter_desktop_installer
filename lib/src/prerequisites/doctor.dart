import 'dart:async';
import 'dart:io';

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
  DoctorReport(this.checks);

  /// All checks that were run.
  final List<DoctorCheck> checks;

  /// `true` if every check passed.
  bool get passed => checks.every((c) => c.ok);

  /// Process exit code: 0 if passed, otherwise 1.
  int get exitCode => passed ? 0 : 1;
}

/// Checks prerequisites such as the Flutter SDK and `flutter doctor`.
class Doctor {
  /// Creates a doctor. Optionally injects a [runner] for testing; defaults
  /// to [Process.run].
  Doctor({ProcessRunner? runner}) : _runner = runner ?? defaultRunner;

  final ProcessRunner _runner;

  /// Runs all checks and returns a [DoctorReport]. Never throws.
  Future<DoctorReport> run({ProcessRunner? runner}) async {
    final effective = runner ?? _runner;
    final checks = <DoctorCheck>[];
    checks.add(await _checkFlutter(effective));
    checks.add(await _checkDoctor(effective));
    return DoctorReport(checks);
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
