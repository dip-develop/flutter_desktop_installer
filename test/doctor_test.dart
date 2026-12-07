import 'dart:io';

import 'package:flutter_desktop_installer/src/prerequisites/doctor.dart';
import 'package:test/test.dart';

void main() {
  Future<ProcessResult> okRunner(
    String executable,
    List<String> args, {
    String? workingDirectory,
  }) async {
    return ProcessResult(0, 0, 'Flutter 3.35.0\n', '');
  }

  test('all checks ok', () async {
    final report = await Doctor(runner: okRunner).run();
    expect(report.checks.length, 2);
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

    final report = await Doctor(runner: absent).run();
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

    final report = await Doctor(runner: throwing).run();
    expect(report.checks[0].ok, false);
    expect(report.passed, false);
    expect(report.exitCode, 1);
  });
}
