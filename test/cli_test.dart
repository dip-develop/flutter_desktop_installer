import 'dart:convert';
import 'dart:io';

import 'package:flutter_desktop_installer/flutter_desktop_installer.dart';
import 'package:flutter_desktop_installer/src/host/platform.dart';
import 'package:flutter_desktop_installer/src/installer/desktop_entry.dart';
import 'package:flutter_desktop_installer/src/installer/installer.dart';
import 'package:flutter_desktop_installer/src/installer/state.dart';
import 'package:flutter_desktop_installer/src/pack/archive.dart';
import 'package:flutter_desktop_installer/src/pack/manifest.dart';
import 'package:flutter_desktop_installer/src/pack/payload.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// Fake installer that records the [InstallInput] it receives without doing a
/// real install; used to exercise the no-subcommand trailer path.
class _RecordingInstaller implements DesktopInstaller {
  InstallInput? lastInput;

  @override
  Future<bool> isInstalled(
      {String? destDir, String? launcherDir, String? launcherName}) async {
    return false;
  }

  @override
  Future<InstallResult> install(InstallInput input) async {
    lastInput = input;
    return InstallResult(destDir: input.destDir, wasUpdated: false);
  }

  @override
  Future<void> uninstall({String? destDir}) async {}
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
        File('${bundle.path}/data.txt').writeAsStringSync('payload');
        return ProcessResult(
            0, 0, '✓ Built ${bundle.path}/wiring_app (x86_64).\n', '');
      }

      final err = StringBuffer();
      final out = StringBuffer();
      final runner = CliRunner(
        stdout: out,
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
      expect(contents, contains('Name=${desktopValue('wiring_app')}'));
      expect(contents,
          contains('Exec=${desktopExecArg('${tmp.path}/dest/wiring_app')}'));
      // The install/update path reports the copy phase on stdout.
      expect(out.toString(), contains('Copying bundle to ${tmp.path}/dest…'));
      expect(out.toString(), contains('  copying… 2 files / 0.0 MB'));

      Directory.current = projectDir;
      try {
        expect(await runner.run(['uninstall']), 0, reason: err.toString());
      } finally {
        Directory.current = originalCwd;
      }
      expect(await Directory('${tmp.path}/dest').exists(), isFalse);
      expect(await desktop.exists(), isFalse);
    });

    test('install shows a build phase line and a heartbeat while building',
        () async {
      final tmp = Directory.systemTemp.createTempSync('runner_heartbeat_');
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
        // Slow the build down so the heartbeat has a chance to fire.
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final bundle =
            Directory('${projectDir.path}/build/linux/x64/release/bundle')
              ..createSync(recursive: true);
        File('${bundle.path}/wiring_app').writeAsStringSync('#!/bin/sh\n');
        return ProcessResult(
            0, 0, '✓ Built ${bundle.path}/wiring_app (x86_64).\n', '');
      }

      final out = StringBuffer();
      final err = StringBuffer();
      final runner = CliRunner(
        stdout: out,
        stderr: err,
        processRunner: fakeRunner,
        installerFactory: (appName) => LinuxInstaller(
          appName: appName,
          homeDir: homeDir,
          shareDir: shareDir,
        ),
        hostPlatform: PlatformKind.linux,
        // Very short cadence so the test completes quickly.
        firstTick: const Duration(milliseconds: 5),
        heartbeatInterval: const Duration(milliseconds: 1),
      );

      final originalCwd = Directory.current;
      Directory.current = projectDir;
      try {
        expect(await runner.run(['install']), 0, reason: err.toString());
      } finally {
        Directory.current = originalCwd;
      }

      expect(out.toString(),
          contains('Building wiring_app (flutter build linux)…'));
      expect(out.toString(), contains('  still building wiring_app ('));
      expect(out.toString(), contains('Copying bundle to ${tmp.path}/dest…'));
    });

    test('update on a fresh machine warns + installs, exit 0', () async {
      final tmp = Directory.systemTemp.createTempSync('runner_update_fresh_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final projectDir = Directory('${tmp.path}/project')..createSync();
      File('${projectDir.path}/pubspec.yaml').writeAsStringSync('''
name: update_app
flutter:
  uses-material-design: true
flutter_desktop_installer:
  installPath: ${tmp.path}/dest
''');
      final shareDir = Directory('${tmp.path}/share');

      Future<ProcessResult> fakeRunner(
        String executable,
        List<String> args, {
        String? workingDirectory,
      }) async {
        final bundle =
            Directory('${projectDir.path}/build/linux/x64/release/bundle')
              ..createSync(recursive: true);
        File('${bundle.path}/update_app').writeAsStringSync('#!/bin/sh\n');
        return ProcessResult(0, 0, '✓ Built ${bundle.path}/update_app.\n', '');
      }

      final out = StringBuffer();
      final err = StringBuffer();
      final runner = CliRunner(
        stdout: out,
        stderr: err,
        processRunner: fakeRunner,
        installerFactory: (appName) => LinuxInstaller(
          appName: appName,
          shareDir: shareDir,
        ),
        hostPlatform: PlatformKind.linux,
      );
      final originalCwd = Directory.current;
      Directory.current = projectDir;
      try {
        expect(await runner.run(['update']), 0, reason: err.toString());
      } finally {
        Directory.current = originalCwd;
      }
      expect(await File('${tmp.path}/dest/update_app').exists(), isTrue,
          reason: err.toString());
      // The app was not installed before, so update warned and installed fresh.
      expect(err.toString(), contains('nothing to update'));
    });

    test('update after an existing install prints Updated', () async {
      final tmp = Directory.systemTemp.createTempSync('runner_update_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final projectDir = Directory('${tmp.path}/project')..createSync();
      File('${projectDir.path}/pubspec.yaml').writeAsStringSync('''
name: update_app
flutter:
  uses-material-design: true
flutter_desktop_installer:
  installPath: ${tmp.path}/dest
''');
      final shareDir = Directory('${tmp.path}/share');

      Future<ProcessResult> fakeRunner(
        String executable,
        List<String> args, {
        String? workingDirectory,
      }) async {
        final bundle =
            Directory('${projectDir.path}/build/linux/x64/release/bundle')
              ..createSync(recursive: true);
        File('${bundle.path}/update_app').writeAsStringSync('#!/bin/sh\n');
        return ProcessResult(0, 0, '✓ Built ${bundle.path}/update_app.\n', '');
      }

      final runner = CliRunner(
        stdout: StringBuffer(),
        stderr: StringBuffer(),
        processRunner: fakeRunner,
        installerFactory: (appName) => LinuxInstaller(
          appName: appName,
          shareDir: shareDir,
        ),
        hostPlatform: PlatformKind.linux,
      );
      final originalCwd = Directory.current;
      Directory.current = projectDir;
      try {
        expect(await runner.run(['install']), 0, reason: 'install failed');
        final out = StringBuffer();
        final err = StringBuffer();
        final updater = CliRunner(
          stdout: out,
          stderr: err,
          processRunner: fakeRunner,
          installerFactory: (appName) => LinuxInstaller(
            appName: appName,
            shareDir: shareDir,
          ),
          hostPlatform: PlatformKind.linux,
        );
        expect(await updater.run(['update']), 0, reason: err.toString());
        expect(out.toString(), contains('Updated update_app'));
      } finally {
        Directory.current = originalCwd;
      }
    });

    test('rename-then-uninstall uses the recorded launcher name', () async {
      final tmp = Directory.systemTemp.createTempSync('runner_rename_un_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final projectDir = Directory('${tmp.path}/project')..createSync();
      File('${projectDir.path}/pubspec.yaml').writeAsStringSync('''
name: rename_app
flutter:
  uses-material-design: true
flutter_desktop_installer:
  installPath: ${tmp.path}/dest
''');
      final shareDir = Directory('${tmp.path}/share');
      // installPath is fixed, so a rename changes only the app/launcher name.
      Directory('${tmp.path}/dest').createSync(recursive: true);
      Directory('${shareDir.path}/applications').createSync(recursive: true);
      File('${shareDir.path}/applications/rename_app.desktop')
          .writeAsStringSync('old');

      Future<ProcessResult> fakeRunner(
        String executable,
        List<String> args, {
        String? workingDirectory,
      }) async {
        final bundle =
            Directory('${projectDir.path}/build/linux/x64/release/bundle')
              ..createSync(recursive: true);
        File('${bundle.path}/rename_app').writeAsStringSync('#!/bin/sh\n');
        return ProcessResult(0, 0, '✓ Built ${bundle.path}/rename_app.\n', '');
      }

      final originalCwd = Directory.current;
      Directory.current = projectDir;
      try {
        // Seed a state file recording the pre-rename launcher name.
        final state = InstallState(
          appName: 'rename_app',
          binaryName: 'rename_app',
          destDir: '${tmp.path}/dest',
          launcherDir: '${shareDir.path}/applications',
          launcherName: 'rename_app.desktop',
          packageVersion: '0.0.1',
          installedAt: '2026-01-01T00:00:00.000Z',
        );
        File('${tmp.path}/dest/${InstallState.fileName}')
            .writeAsStringSync(jsonEncode(state.toJson()));

        final runner = CliRunner(
          stdout: StringBuffer(),
          stderr: StringBuffer(),
          processRunner: fakeRunner,
          installerFactory: (appName) => LinuxInstaller(
            appName: appName,
            shareDir: shareDir,
          ),
          hostPlatform: PlatformKind.linux,
        );
        // Fresh process (no _lastInput): uninstall must fall back to the
        // launcher name recorded in the state file, not the default
        // `rename_app.desktop`.
        expect(await runner.run(['uninstall']), 0, reason: 'uninstall failed');
        expect(
            await File('${shareDir.path}/applications/rename_app.desktop')
                .exists(),
            isFalse,
            reason: 'uninstall must use the state-recorded launcher name');
        expect(await Directory('${tmp.path}/dest').exists(), isFalse);
      } finally {
        Directory.current = originalCwd;
      }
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

    test('export writes to a custom -o output path with the mode flag',
        () async {
      final tmp = Directory.systemTemp.createTempSync('runner_export_o_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final projectDir = Directory(p.join(tmp.path, 'project'))..createSync();
      File(p.join(projectDir.path, 'pubspec.yaml')).writeAsStringSync('''
name: export_app
flutter:
  uses-material-design: true
''');
      final seenArgs = <List<String>>[];
      Future<ProcessResult> fakeRunner(
        String executable,
        List<String> args, {
        String? workingDirectory,
      }) async {
        seenArgs.add(args);
        final bundle = Directory(
            p.join(projectDir.path, 'build', 'linux', 'x64', 'debug', 'bundle'))
          ..createSync(recursive: true);
        File(p.join(bundle.path, 'export_app'))
            .writeAsStringSync('#!/bin/sh\n');
        return ProcessResult(0, 0,
            '✓ Built ${p.join(bundle.path, 'export_app')} (x86_64).\n', '');
      }

      final out = StringBuffer();
      final err = StringBuffer();
      final runner = CliRunner(
        stdout: out,
        stderr: err,
        processRunner: fakeRunner,
        hostPlatform: PlatformKind.linux,
      );
      final outPath = p.join(tmp.path, 'custom_installer');
      final originalCwd = Directory.current;
      Directory.current = projectDir;
      try {
        expect(await runner.run(['export', '--debug', '-o', outPath]), 0,
            reason: err.toString());
      } finally {
        Directory.current = originalCwd;
      }
      expect(await File(outPath).exists(), isTrue);
      expect(seenArgs.any((a) => a.contains('--debug')), isTrue,
          reason: 'args: $seenArgs');
      expect(out.toString(), contains('Exported installer for export_app'));
    });

    test('export default output path is <project>/dist/<app>-<platform>',
        () async {
      final tmp = Directory.systemTemp.createTempSync('runner_export_def_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final projectDir = Directory(p.join(tmp.path, 'project'))..createSync();
      File(p.join(projectDir.path, 'pubspec.yaml')).writeAsStringSync('''
name: export_app
flutter:
  uses-material-design: true
''');
      Future<ProcessResult> fakeRunner(
        String executable,
        List<String> args, {
        String? workingDirectory,
      }) async {
        final bundle = Directory(p.join(
            projectDir.path, 'build', 'linux', 'x64', 'release', 'bundle'))
          ..createSync(recursive: true);
        File(p.join(bundle.path, 'export_app'))
            .writeAsStringSync('#!/bin/sh\n');
        return ProcessResult(0, 0, '', '');
      }

      final out = StringBuffer();
      final err = StringBuffer();
      final runner = CliRunner(
        stdout: out,
        stderr: err,
        processRunner: fakeRunner,
        hostPlatform: PlatformKind.linux,
      );
      final originalCwd = Directory.current;
      Directory.current = projectDir;
      try {
        expect(await runner.run(['export']), 0, reason: err.toString());
      } finally {
        Directory.current = originalCwd;
      }
      final defaultPath =
          p.join(projectDir.path, 'dist', 'export_app-linux-installer');
      expect(await File(defaultPath).exists(), isTrue);
      expect(out.toString(), contains('Exported installer for export_app'));
    });

    test('export with no project returns 64', () async {
      final runner = CliRunner(
        stdout: StringBuffer(),
        stderr: StringBuffer(),
        hostPlatform: PlatformKind.linux,
      );
      expect(await runner.run(['export']), 64);
    });

    test('export with a failing build returns 70', () async {
      final tmp = Directory.systemTemp.createTempSync('runner_export_fail_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final projectDir = Directory(p.join(tmp.path, 'project'))..createSync();
      File(p.join(projectDir.path, 'pubspec.yaml')).writeAsStringSync('''
name: export_app
flutter:
  uses-material-design: true
''');
      Future<ProcessResult> fakeRunner(
        String executable,
        List<String> args, {
        String? workingDirectory,
      }) async {
        return ProcessResult(1, 1, '', 'build exploded');
      }

      final err = StringBuffer();
      final runner = CliRunner(
        stdout: StringBuffer(),
        stderr: err,
        processRunner: fakeRunner,
        hostPlatform: PlatformKind.linux,
      );
      final originalCwd = Directory.current;
      Directory.current = projectDir;
      try {
        expect(await runner.run(['export']), 70);
      } finally {
        Directory.current = originalCwd;
      }
      expect(err.toString(), contains('flutter build failed'));
    });

    test('no-subcommand run with a payload trailer installs and returns 0',
        () async {
      final tmp = Directory.systemTemp.createTempSync('runner_trailer_ok_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final exeFile = File(p.join(tmp.path, 'fake_exe'));
      exeFile.writeAsBytesSync([1, 2, 3]);
      final bundle = Directory(p.join(tmp.path, 'bundle'))..createSync();
      File(p.join(bundle.path, 'app')).writeAsStringSync('data');
      final manifest = InstallManifest(
        appName: 'myapp',
        binaryName: 'myapp',
        platform: PlatformKind.current().name,
        buildMode: 'release',
        buildTarget: PlatformKind.current().buildTarget,
        installerVersion: packageVersion,
      );
      final tarGz = await buildPayloadArchive(
        bundlePath: bundle.path,
        manifestJson: jsonEncode(manifest.toJson()),
      );
      await appendPayload(outputPath: exeFile.path, payloadBytes: tarGz);

      final out = StringBuffer();
      final err = StringBuffer();
      final recorder = _RecordingInstaller();
      final called = <String>[];
      final runner = CliRunner(
        stdout: out,
        stderr: err,
        installerFactory: (name) {
          called.add(name);
          return recorder;
        },
        resolvedExecutablePath: exeFile.path,
      );
      expect(await runner.run([]), 0, reason: err.toString());
      expect(called, ['myapp']);
      expect(recorder.lastInput!.appName, 'myapp');
      expect(recorder.lastInput!.bundlePath, isNotEmpty);
      expect(recorder.lastInput!.icon, isNull);
    });

    test('no-subcommand run rejects a platform-mismatched payload with 69',
        () async {
      final tmp =
          Directory.systemTemp.createTempSync('runner_trailer_mismatch_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final exeFile = File(p.join(tmp.path, 'fake_exe'));
      exeFile.writeAsBytesSync([1, 2, 3]);
      final bundle = Directory(p.join(tmp.path, 'bundle'))..createSync();
      File(p.join(bundle.path, 'app')).writeAsStringSync('data');
      final otherPlatform =
          PlatformKind.current() == PlatformKind.linux ? 'windows' : 'linux';
      final manifest = InstallManifest(
        appName: 'myapp',
        binaryName: 'myapp',
        platform: otherPlatform,
        buildMode: 'release',
        buildTarget: PlatformKind.current().buildTarget,
        installerVersion: packageVersion,
      );
      final tarGz = await buildPayloadArchive(
        bundlePath: bundle.path,
        manifestJson: jsonEncode(manifest.toJson()),
      );
      await appendPayload(outputPath: exeFile.path, payloadBytes: tarGz);

      final err = StringBuffer();
      final runner = CliRunner(
        stdout: StringBuffer(),
        stderr: err,
        installerFactory: (_) => _RecordingInstaller(),
        resolvedExecutablePath: exeFile.path,
      );
      expect(await runner.run([]), 69);
      expect(err.toString(), contains('unsupported platform'));
    });
  });
}
