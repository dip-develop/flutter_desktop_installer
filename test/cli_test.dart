import 'dart:io';

import 'package:flutter_install_app/flutter_install_app.dart';
import 'package:flutter_install_app/src/installer/installer.dart';
import 'package:test/test.dart';

void main() {
  group('CliRunner', () {
    test('--help returns 0', () async {
      final code = await CliRunner().run(['--help']);
      expect(code, 0);
    });

    test('--version returns 0', () async {
      final code = await CliRunner().run(['--version']);
      expect(code, 0);
    });

    test('no command returns 64', () async {
      final code = await CliRunner().run([]);
      expect(code, 64);
    });

    test('unknown command returns 64', () async {
      final code = await CliRunner().run(['bogus']);
      expect(code, 64);
    });

    test('install/uninstall happy path with injected runner + installer',
        () async {
      final tmp = Directory.systemTemp.createTempSync('runner_wiring_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final projectDir = Directory('${tmp.path}/project')..createSync();
      File('${projectDir.path}/pubspec.yaml').writeAsStringSync('''
name: wiring_app
flutter:
  uses-material-design: true
flutter_install:
  installPath: ${tmp.path}/dest
''');
      final homeDir = Directory('${tmp.path}/home')..createSync();
      final shareDir = Directory('${tmp.path}/share');

      Future<ProcessResult> fakeRunner(
        String executable,
        List<String> args, {
        String? workingDirectory,
      }) async {
        // Simulate `flutter build linux`: emit the bundle on disk and
        // report it the way the flutter CLI does.
        final bundle =
            Directory('${projectDir.path}/build/linux/x64/release/bundle')
              ..createSync(recursive: true);
        File('${bundle.path}/wiring_app').writeAsStringSync('#!/bin/sh\n');
        return ProcessResult(
            0, 0, '✓ Built ${bundle.path}/wiring_app (x86_64).\n', '');
      }

      final err = StringBuffer();
      final runner = CliRunner(
        stdout: StringBuffer(),
        stderr: err,
        processRunner: fakeRunner,
        installerFactory: (appName) => LinuxInstaller(
          appName: appName,
          homeDir: homeDir,
          shareDir: shareDir,
        ),
      );

      final originalCwd = Directory.current;
      Directory.current = projectDir;
      try {
        expect(await runner.run(['install']), 0, reason: err.toString());
      } finally {
        Directory.current = originalCwd;
      }

      expect(await File('${tmp.path}/dest/wiring_app').exists(), isTrue);
      final desktop = File('${shareDir.path}/applications/wiring_app.desktop');
      expect(await desktop.exists(), isTrue);
      final contents = await desktop.readAsString();
      expect(contents, contains('Name="wiring_app"'));
      expect(contents, contains('Exec="${tmp.path}/dest/wiring_app"'));

      Directory.current = projectDir;
      try {
        expect(await runner.run(['uninstall']), 0, reason: err.toString());
      } finally {
        Directory.current = originalCwd;
      }
      expect(await Directory('${tmp.path}/dest').exists(), isFalse);
      expect(await desktop.exists(), isFalse);
    });
  });
}
