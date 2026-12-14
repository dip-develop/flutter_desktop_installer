import 'dart:io';

import 'package:flutter_desktop_installer/src/host/platform.dart';
import 'package:flutter_desktop_installer/src/prerequisites/doctor.dart';
import 'package:test/test.dart';

/// Runner that satisfies every macOS prerequisite check.
Future<ProcessResult> macOsOkRunner(
  String executable,
  List<String> args, {
  String? workingDirectory,
}) async {
  switch (executable) {
    case 'flutter':
      return ProcessResult(0, 0, 'Flutter 3.35.0\n', '');
    case 'xcode-select':
      return ProcessResult(0, 0, '/Library/Developer/CommandLineTools\n', '');
    case 'cmake':
      return ProcessResult(0, 0, 'cmake version 3.28.1\n\nCMake ...\n', '');
    case 'ninja':
      return ProcessResult(0, 0, '1.11.1\n', '');
  }
  return ProcessResult(0, 127, '', '');
}

/// Runner that throws for [missing], delegating everything else to
/// [macOsOkRunner].
Future<ProcessResult> macOsMissingRunner(
  String missing,
  String executable,
  List<String> args, {
  String? workingDirectory,
}) async {
  if (executable == missing) {
    throw StateError('Process.run failed: $missing not found');
  }
  return macOsOkRunner(executable, args, workingDirectory: workingDirectory);
}

void main() {
  Future<ProcessResult> okRunner(
    String executable,
    List<String> args, {
    String? workingDirectory,
  }) async {
    return ProcessResult(0, 0, 'Flutter 3.35.0\n', '');
  }

  group('linux', () {
    test('all checks ok', () async {
      final report =
          await Doctor(runner: okRunner).run(platform: PlatformKind.linux);
      expect(report.checks.length, 2);
      expect(report.checks.map((c) => c.name), ['flutter', 'flutter_doctor']);
      expect(report.passed, true);
      expect(report.exitCode, 0);
      expect(report.checks[0].ok, true);
      expect(report.checks[0].detail, '3.35');
    });

    test('flutter absent', () async {
      Future<ProcessResult> absent(
        String executable,
        List<String> args, {
        String? workingDirectory,
      }) async {
        return ProcessResult(0, 127, '', '');
      }

      final report =
          await Doctor(runner: absent).run(platform: PlatformKind.linux);
      expect(report.checks[0].ok, false);
      expect(report.passed, false);
      expect(report.exitCode, 1);
    });

    test('exception in runner does not crash', () async {
      Future<ProcessResult> throwing(
        String executable,
        List<String> args, {
        String? workingDirectory,
      }) async {
        throw StateError('Process.run failed: flutter not found');
      }

      final report =
          await Doctor(runner: throwing).run(platform: PlatformKind.linux);
      expect(report.checks[0].ok, false);
      expect(report.passed, false);
      expect(report.exitCode, 1);
    });
  });

  group('windows', () {
    test('all checks ok', () async {
      final report =
          await Doctor(runner: okRunner).run(platform: PlatformKind.windows);
      expect(report.checks.length, 2);
      expect(report.checks.map((c) => c.name), ['flutter', 'flutter_doctor']);
      expect(report.passed, true);
      expect(report.exitCode, 0);
      expect(report.checks[0].ok, true);
      expect(report.checks[0].detail, '3.35');
    });

    test('flutter absent', () async {
      Future<ProcessResult> absent(
        String executable,
        List<String> args, {
        String? workingDirectory,
      }) async {
        return ProcessResult(0, 127, '', '');
      }

      final report =
          await Doctor(runner: absent).run(platform: PlatformKind.windows);
      expect(report.checks[0].ok, false);
      expect(report.passed, false);
      expect(report.exitCode, 1);
    });

    test('exception in runner does not crash', () async {
      Future<ProcessResult> throwing(
        String executable,
        List<String> args, {
        String? workingDirectory,
      }) async {
        throw StateError('Process.run failed: flutter not found');
      }

      final report =
          await Doctor(runner: throwing).run(platform: PlatformKind.windows);
      expect(report.checks[0].ok, false);
      expect(report.passed, false);
      expect(report.exitCode, 1);
    });
  });

  group('macos', () {
    test('all checks ok: flutter + native toolchain', () async {
      final report =
          await Doctor(runner: macOsOkRunner).run(platform: PlatformKind.macos);
      expect(report.checks.length, 4);
      expect(report.checks.map((c) => c.name),
          ['flutter', 'xcode-select', 'cmake', 'ninja']);
      expect(report.passed, true);
      expect(report.exitCode, 0);
      expect(report.checks[1].detail, '/Library/Developer/CommandLineTools');
      expect(report.checks[2].detail, 'cmake version 3.28.1');
      expect(report.checks[3].detail, '1.11.1');
    });

    test('xcode-select missing fails that check only', () async {
      final report = await Doctor(
        runner: (executable, args, {workingDirectory}) => macOsMissingRunner(
            'xcode-select', executable, args,
            workingDirectory: workingDirectory),
      ).run(platform: PlatformKind.macos);
      expect(report.checks.length, 4);
      expect(report.checks[0].ok, true);
      expect(report.checks[1].ok, false);
      expect(report.checks[1].detail, 'not found');
      expect(report.checks[2].ok, true);
      expect(report.checks[3].ok, true);
      expect(report.passed, false);
      expect(report.exitCode, 1);
    });

    test('cmake and ninja missing fail those checks only', () async {
      Future<ProcessResult> runner(
        String executable,
        List<String> args, {
        String? workingDirectory,
      }) async {
        if (executable == 'cmake' || executable == 'ninja') {
          return ProcessResult(0, 127, '', '');
        }
        return macOsOkRunner(executable, args,
            workingDirectory: workingDirectory);
      }

      final report =
          await Doctor(runner: runner).run(platform: PlatformKind.macos);
      expect(report.checks.length, 4);
      expect(report.checks[0].ok, true);
      expect(report.checks[1].ok, true);
      expect(report.checks[2].ok, false);
      expect(report.checks[3].ok, false);
      expect(report.passed, false);
      expect(report.exitCode, 1);
    });
  });

  group('update hint', () {
    test('newer version sets updateHint but keeps exitCode 0', () async {
      final report = await Doctor(
        runner: okRunner,
        latestVersionFetcher: () async => '0.5.0',
      ).run(platform: PlatformKind.linux);
      expect(report.updateHint, isNotNull);
      expect(report.updateHint, contains('0.5.0'));
      // The hint is informational only: prerequisites still pass.
      expect(report.passed, true);
      expect(report.exitCode, 0);
    });

    test('newer version does not clear a failing exitCode', () async {
      Future<ProcessResult> absent(
        String executable,
        List<String> args, {
        String? workingDirectory,
      }) async {
        return ProcessResult(0, 127, '', '');
      }

      final report = await Doctor(
        runner: absent,
        latestVersionFetcher: () async => '0.5.0',
      ).run(platform: PlatformKind.linux);
      expect(report.updateHint, isNotNull);
      // A prerequisite failure still fails the doctor, hint notwithstanding.
      expect(report.exitCode, 1);
    });

    test('older version yields no hint', () async {
      final report = await Doctor(
        runner: okRunner,
        latestVersionFetcher: () async => '0.3.0',
      ).run(platform: PlatformKind.linux);
      expect(report.updateHint, isNull);
      expect(report.exitCode, 0);
    });

    test('fetcher returning null (network down) yields no hint', () async {
      final report = await Doctor(
        runner: okRunner,
        latestVersionFetcher: () async => null,
      ).run(platform: PlatformKind.linux);
      expect(report.updateHint, isNull);
      expect(report.exitCode, 0);
    });

    test('no fetcher injected stays hermetic with no hint', () async {
      final report =
          await Doctor(runner: okRunner).run(platform: PlatformKind.linux);
      expect(report.updateHint, isNull);
      expect(report.exitCode, 0);
    });
  });
}
