import 'dart:convert';
import 'dart:io';

import 'package:flutter_desktop_installer/flutter_desktop_installer.dart';
import 'package:flutter_desktop_installer/src/host/platform.dart';
import 'package:flutter_desktop_installer/src/installer/installer.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// Mirrors [LinuxInstaller]'s .desktop value quoting: values are wrapped in
/// double quotes with embedded backslashes/quotes escaped. On Windows, temp
/// paths contain backslashes, so the `Exec=` line doubles them; on Linux
/// this is the identity for the paths used here.
String _desktopQuoted(String value) {
  final escaped = value
      .replaceAll(r'\', r'\\')
      .replaceAll('"', r'\"')
      .replaceAll('\r', r'\r')
      .replaceAll('\n', r'\n');
  return '"$escaped"';
}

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
flutter_desktop_installer:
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
        // The wiring test simulates a Linux host on any CI platform.
        hostPlatform: PlatformKind.linux,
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
      expect(contents,
          contains('Exec=${_desktopQuoted('${tmp.path}/dest/wiring_app')}'));

      Directory.current = projectDir;
      try {
        expect(await runner.run(['uninstall']), 0, reason: err.toString());
      } finally {
        Directory.current = originalCwd;
      }
      expect(await Directory('${tmp.path}/dest').exists(), isFalse);
      expect(await desktop.exists(), isFalse);
    });

    test('macOS host: builds the macos target and installs the .app bundle',
        () async {
      final tmp = Directory.systemTemp.createTempSync('runner_macos_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final projectDir = Directory('${tmp.path}/project')..createSync();
      File('${projectDir.path}/pubspec.yaml').writeAsStringSync('''
name: mac_app
flutter:
  uses-material-design: true
flutter_desktop_installer:
  installPath: ${tmp.path}/Applications/mac_app
''');
      final appsDir = Directory('${tmp.path}/Applications');
      final calls = <List<String>>[];

      Future<ProcessResult> fakeRunner(
        String executable,
        List<String> args, {
        String? workingDirectory,
      }) async {
        calls.add([executable, ...args]);
        // Simulate `flutter build macos`: emit the .app bundle on disk and
        // report it the way the flutter CLI does (pointing at the
        // executable inside the bundle).
        final app = Directory(
            '${projectDir.path}/build/macos/Build/Products/Release/mac_app.app')
          ..createSync(recursive: true);
        Directory('${app.path}/Contents/MacOS').createSync(recursive: true);
        File('${app.path}/Contents/Info.plist').writeAsStringSync('<plist/>');
        File('${app.path}/Contents/MacOS/mac_app')
            .writeAsStringSync('#!/bin/sh\n');
        return ProcessResult(
            0, 0, '✓ Built ${app.path}/Contents/MacOS/mac_app.\n', '');
      }

      final out = StringBuffer();
      final err = StringBuffer();
      final runner = CliRunner(
        stdout: out,
        stderr: err,
        processRunner: fakeRunner,
        installerFactory: (appName) => MacOSInstaller(
          appName: appName,
          homeDir: Directory(tmp.path),
          applicationsDir: appsDir,
        ),
        // The wiring test simulates a macOS host on any CI platform.
        hostPlatform: PlatformKind.macos,
      );

      final originalCwd = Directory.current;
      Directory.current = projectDir;
      try {
        expect(await runner.run(['install']), 0, reason: err.toString());
      } finally {
        Directory.current = originalCwd;
      }

      // The build targeted the macos platform.
      expect(calls.any((a) => a[0] == 'flutter' && a.contains('macos')), isTrue,
          reason: 'calls: $calls');
      // The installed .app bundle landed in the Applications directory.
      expect(await Directory('${appsDir.path}/mac_app.app').exists(), isTrue);
      expect(
          await File('${appsDir.path}/mac_app.app/Contents/MacOS/mac_app')
              .exists(),
          isTrue);
      expect(out.toString(), contains('Installed mac_app'));
      // macOS has no .desktop launcher concept.
      expect(out.toString(), isNot(contains('Launcher:')));
    });

    test(
        'Windows host: builds the windows target, installs the bundle and shortcut',
        () async {
      final tmp = Directory.systemTemp.createTempSync('runner_windows_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final projectDir = Directory('${tmp.path}/project')..createSync();
      File('${projectDir.path}/pubspec.yaml').writeAsStringSync('''
name: win_app
flutter:
  uses-material-design: true
flutter_desktop_installer:
  installPath: ${tmp.path}/dest
''');
      final startMenu = Directory(p.join(tmp.path, 'StartMenu'));
      final calls = <List<String>>[];

      Future<ProcessResult> fakeRunner(
        String executable,
        List<String> args, {
        String? workingDirectory,
      }) async {
        calls.add([executable, ...args]);
        if (executable == 'powershell') {
          // Decode the -EncodedCommand payload (base64 UTF-16LE) and write
          // the shortcut the script would create.
          final bytes = base64.decode(args.last);
          final units = <int>[];
          for (var i = 0; i + 1 < bytes.length; i += 2) {
            units.add(bytes[i] | (bytes[i + 1] << 8));
          }
          final script = String.fromCharCodes(units);
          final match = RegExp(r"CreateShortcut\('(.+?)'\)").firstMatch(script);
          if (match != null) {
            File(match.group(1)!).writeAsStringSync('fake-lnk');
          }
          return ProcessResult(0, 0, '', '');
        }
        // Simulate `flutter build windows`: emit the bundle on disk and
        // report it the way the flutter CLI does (pointing at the exe).
        final bundle = Directory(p.join(
            projectDir.path, 'build', 'windows', 'x64', 'runner', 'Release'))
          ..createSync(recursive: true);
        Directory(p.join(bundle.path, 'data')).createSync(recursive: true);
        File(p.join(bundle.path, 'win_app.exe')).writeAsStringSync('MZ');
        File(p.join(bundle.path, 'data', 'app.so'))
            .writeAsStringSync('payload');
        return ProcessResult(
            0, 0, '✓ Built ${p.join(bundle.path, 'win_app.exe')} (x64).\n', '');
      }

      final out = StringBuffer();
      final err = StringBuffer();
      final runner = CliRunner(
        stdout: out,
        stderr: err,
        processRunner: fakeRunner,
        installerFactory: (appName) => WindowsInstaller(
          appName: appName,
          localAppDataDir: Directory(tmp.path),
          startMenuDir: startMenu,
          runner: fakeRunner,
        ),
        // The wiring test simulates a Windows host on any CI platform.
        hostPlatform: PlatformKind.windows,
      );

      final originalCwd = Directory.current;
      Directory.current = projectDir;
      try {
        expect(await runner.run(['install']), 0, reason: err.toString());
      } finally {
        Directory.current = originalCwd;
      }

      // The build targeted the windows platform.
      expect(
          calls.any((a) => a[0] == 'flutter' && a.contains('windows')), isTrue,
          reason: 'calls: $calls');
      // The bundle landed in the install destination, shortcut created.
      expect(
          await File(p.join(tmp.path, 'dest', 'win_app.exe')).exists(), isTrue);
      expect(await File(p.join(tmp.path, 'dest', 'data', 'app.so')).exists(),
          isTrue);
      expect(
          await File(p.join(startMenu.path, 'win_app.lnk')).exists(), isTrue);
      expect(out.toString(), contains('Installed win_app'));
      expect(out.toString(), contains('Launcher:'));
    });

    test('platform gate accepts every supported kind (never 69)', () async {
      // Exit 69 is only reachable when host detection throws on an
      // unrecognized OS (PlatformKind.current), which cannot be injected —
      // see the reachability note in _requireSupported (runner.dart) and
      // the unknown-OS throw coverage in platform_test.dart. Every wired
      // kind must pass the gate instead: `info` exits 0 without the
      // "unsupported platform" message.
      final tmp = Directory.systemTemp.createTempSync('runner_gate_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final projectDir = Directory(p.join(tmp.path, 'project'))..createSync();
      File(p.join(projectDir.path, 'pubspec.yaml')).writeAsStringSync('''
name: gate_app
flutter:
  uses-material-design: true
''');
      final originalCwd = Directory.current;
      Directory.current = projectDir;
      try {
        for (final kind in PlatformKind.values) {
          final err = StringBuffer();
          final runner = CliRunner(
            stdout: StringBuffer(),
            stderr: err,
            hostPlatform: kind,
          );
          expect(await runner.run(['info']), 0,
              reason: 'kind: $kind, stderr: $err');
          expect(err.toString(), isNot(contains('unsupported platform')),
              reason: 'kind: $kind');
        }
      } finally {
        Directory.current = originalCwd;
      }
    });
  });
}
