import 'dart:io';

import 'package:flutter_desktop_installer/src/host/platform.dart';
import 'package:flutter_desktop_installer/src/launch/launcher.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  group('resolveLaunchCommand', () {
    test('macOS uses `open` with the bundle path', () {
      final (exe, args) = resolveLaunchCommand(
        platform: PlatformKind.macos,
        destDir: '/apps/MyApp.app',
      );
      expect(exe, 'open');
      expect(args, ['/apps/MyApp.app']);
    });

    test('linux launches the runnable binary from destDir + binaryName', () {
      final (exe, args) = resolveLaunchCommand(
        platform: PlatformKind.linux,
        destDir: '/dest',
        binaryName: 'myapp',
      );
      expect(exe, p.join('/dest', 'myapp'));
      expect(args, isEmpty);
    });

    test('linux defaults binaryName to app', () {
      final (exe, _) = resolveLaunchCommand(
        platform: PlatformKind.linux,
        destDir: '/dest',
      );
      expect(exe, p.join('/dest', 'app'));
    });

    test('windows with binaryName resolves the .exe path', () {
      final (exe, args) = resolveLaunchCommand(
        platform: PlatformKind.windows,
        destDir: '/dest',
        binaryName: 'myapp',
      );
      expect(exe, p.join('/dest', 'myapp.exe'));
      expect(args, isEmpty);
    });

    test('windows with no binaryName falls back to the first .exe', () {
      final tmp = Directory.systemTemp.createTempSync('launch_win_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      File(p.join(tmp.path, 'foo.exe')).writeAsStringSync('MZ');
      final (exe, _) = resolveLaunchCommand(
        platform: PlatformKind.windows,
        destDir: tmp.path,
      );
      expect(exe, p.join(tmp.path, 'foo.exe'));
    });

    test('windows with no binaryName and no exe does not throw', () {
      final tmp = Directory.systemTemp.createTempSync('launch_win_empty_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final (exe, _) = resolveLaunchCommand(
        platform: PlatformKind.windows,
        destDir: tmp.path,
      );
      expect(exe, p.join(tmp.path, 'app.exe'));
    });
  });
}
