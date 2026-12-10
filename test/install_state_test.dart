import 'dart:io';

import 'package:flutter_desktop_installer/src/installer/state.dart';
import 'package:test/test.dart';

void main() {
  group('InstallState', () {
    test('round-trips through JSON', () {
      final state = InstallState(
        appName: 'My App',
        binaryName: 'my_app',
        icon: '/abs/assets/icon.png',
        destDir: '/dest/my_app',
        launcherDir: '/share/applications',
        launcherName: 'my_app.desktop',
        packageVersion: '1.2.3',
        installedAt: '2026-01-01T00:00:00.000Z',
      );
      final roundTripped = InstallState.fromJson(state.toJson());
      expect(roundTripped.appName, state.appName);
      expect(roundTripped.binaryName, state.binaryName);
      expect(roundTripped.icon, state.icon);
      expect(roundTripped.destDir, state.destDir);
      expect(roundTripped.launcherDir, state.launcherDir);
      expect(roundTripped.launcherName, state.launcherName);
      expect(roundTripped.packageVersion, state.packageVersion);
      expect(roundTripped.installedAt, state.installedAt);
    });

    test('round-trip preserves null Linux-only fields and icon', () {
      final state = InstallState(
        appName: 'App',
        binaryName: 'app',
        destDir: '/dest/app',
        packageVersion: '0.1.0',
        installedAt: '2026-01-01T00:00:00.000Z',
      );
      final roundTripped = InstallState.fromJson(state.toJson());
      expect(roundTripped.icon, isNull);
      expect(roundTripped.launcherDir, isNull);
      expect(roundTripped.launcherName, isNull);
    });

    test('tryParse returns null for a missing file', () {
      final tmp = Directory.systemTemp.createTempSync('state_missing_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final file = File('${tmp.path}/${InstallState.fileName}');
      expect(InstallState.tryParse(file), isNull);
    });

    test('tryParse returns null for corrupt JSON', () {
      final tmp = Directory.systemTemp.createTempSync('state_corrupt_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final file = File('${tmp.path}/${InstallState.fileName}')
        ..writeAsStringSync('{not valid json');
      expect(InstallState.tryParse(file), isNull);
    });

    test('tryParse returns null for a future schema version', () {
      final tmp = Directory.systemTemp.createTempSync('state_future_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final file = File('${tmp.path}/${InstallState.fileName}')
        ..writeAsStringSync(
            '{"schemaVersion": 99, "appName": "x", "binaryName": "x"}');
      expect(InstallState.tryParse(file), isNull);
    });

    test('tryParse returns null for a type-corrupt version-1 file', () {
      final tmp = Directory.systemTemp.createTempSync('state_typed_corrupt_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final file = File('${tmp.path}/${InstallState.fileName}')
        ..writeAsStringSync('{"schemaVersion":1,"appName":5,"binaryName":"b"}');
      expect(InstallState.tryParse(file), isNull);
    });

    test('tryParse returns a state for a valid file', () {
      final tmp = Directory.systemTemp.createTempSync('state_valid_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final file = File('${tmp.path}/${InstallState.fileName}')
        ..writeAsStringSync('{"schemaVersion":1,"appName":"A","binaryName":"b",'
            '"destDir":"/d","packageVersion":"0.0.1",'
            '"installedAt":"2026-01-01T00:00:00.000Z"}');
      final state = InstallState.tryParse(file);
      expect(state, isNotNull);
      expect(state!.appName, 'A');
      expect(state.destDir, '/d');
    });
  });
}
