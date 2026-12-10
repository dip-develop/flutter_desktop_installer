import 'dart:convert';
import 'dart:io';

import 'package:flutter_desktop_installer/src/installer/copy.dart';
import 'package:flutter_desktop_installer/src/installer/desktop_entry.dart';
import 'package:flutter_desktop_installer/src/installer/installer.dart';
import 'package:flutter_desktop_installer/src/installer/state.dart';
import 'package:flutter_desktop_installer/src/reporting/logger.dart';
import 'package:flutter_desktop_installer/src/version.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

Future<Directory> _makeTempDir() async {
  final dir = await Directory.systemTemp.createTemp('installer_test_');
  addTearDown(() => dir.delete(recursive: true));
  return dir;
}

Future<Directory> _makeBundle(Directory root, String appName) async {
  final bundle = Directory('${root.path}/bundle')..createSync(recursive: true);
  await File('${bundle.path}/$appName').writeAsString('#!/bin/sh\n');
  await File('${bundle.path}/data.txt').writeAsString('payload');
  return bundle;
}

/// Creates a minimal macOS `.app` bundle under [root] and returns it.
Directory _makeAppBundle(Directory root, String appName) {
  final app = Directory('${root.path}/$appName.app')
    ..createSync(recursive: true);
  Directory('${app.path}/Contents/MacOS').createSync(recursive: true);
  Directory('${app.path}/Contents/Resources').createSync(recursive: true);
  File('${app.path}/Contents/Info.plist').writeAsStringSync('''
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
  <key>CFBundleName</key>
  <string>$appName</string>
</dict>
</plist>
''');
  File('${app.path}/Contents/MacOS/$appName').writeAsStringSync('#!/bin/sh\n');
  return app;
}

/// Records every external command the installer runs; optionally fails on
/// every call (to exercise best-effort paths).
class _FakeRunner {
  _FakeRunner({this.fail = false});

  /// When true, every call throws (simulates a missing/broken tool).
  final bool fail;

  /// Recorded calls as `[executable, ...args]`.
  final calls = <List<String>>[];

  Future<ProcessResult> call(
    String executable,
    List<String> args, {
    String? workingDirectory,
  }) async {
    calls.add([executable, ...args]);
    if (fail) {
      throw ProcessException(executable, args, 'fake failure', 1);
    }
    return ProcessResult(0, 0, '', '');
  }

  bool sawCall(String executableSuffix, List<String> expectedArgs) =>
      calls.any((c) =>
          c[0].endsWith(executableSuffix) &&
          c.skip(1).join(' ') == expectedArgs.join(' '));
}

/// Creates a minimal Windows bundle under [root] and returns it: one `*.exe`
/// plus a `data` subdirectory (mirrors `flutter build windows` output).
Directory _makeWindowsBundle(Directory root, String appName,
    {String exe = 'myapp.exe'}) {
  final bundle = Directory(p.join(root.path, 'bundle'))
    ..createSync(recursive: true);
  File(p.join(bundle.path, exe)).writeAsStringSync('MZ');
  Directory(p.join(bundle.path, 'data')).createSync(recursive: true);
  File(p.join(bundle.path, 'data', 'app.so')).writeAsStringSync('payload');
  return bundle;
}

/// Decodes a `powershell -EncodedCommand` payload (base64 of UTF-16LE).
String _decodeEncodedCommand(String encoded) {
  final bytes = base64.decode(encoded);
  final units = <int>[];
  for (var i = 0; i + 1 < bytes.length; i += 2) {
    units.add(bytes[i] | (bytes[i + 1] << 8));
  }
  return String.fromCharCodes(units);
}

/// Records `powershell` calls; on success, writes the shortcut file the
/// decoded script would create (so the installer's post-check passes).
class _FakePsRunner {
  _FakePsRunner({this.fail = false});

  /// When true, every call throws (simulates a missing/broken PowerShell).
  final bool fail;

  /// Recorded calls as `[executable, ...args]`.
  final calls = <List<String>>[];

  Future<ProcessResult> call(
    String executable,
    List<String> args, {
    String? workingDirectory,
  }) async {
    calls.add([executable, ...args]);
    if (fail) {
      throw ProcessException(executable, args, 'fake failure', 1);
    }
    final script = _decodeEncodedCommand(args.last);
    final match = RegExp(r"CreateShortcut\('(.+?)'\)").firstMatch(script);
    if (match != null) {
      File(match.group(1)!).writeAsStringSync('fake-lnk');
    }
    return ProcessResult(0, 0, '', '');
  }
}

void main() {
  test('install copies bundle tree into destDir', () async {
    final tmp = await _makeTempDir();
    final bundle = await _makeBundle(tmp, 'myapp');
    final destDir = Directory('${tmp.path}/dest');
    final installer =
        LinuxInstaller(appName: 'myapp', shareDir: Directory(tmp.path));
    final result = await installer.install(InstallInput(
      bundlePath: bundle.path,
      appName: 'myapp',
      destDir: destDir.path,
      launcherDir: '${tmp.path}/launchers',
      launcherName: 'myapp.desktop',
    ));
    expect(result.destDir, destDir.path);
    expect(await File('${destDir.path}/data.txt').exists(), isTrue);
    expect(await File('${destDir.path}/myapp').exists(), isTrue);
  });

  test('install reports copy progress into the given sink', () async {
    final tmp = await _makeTempDir();
    final bundle = await _makeBundle(tmp, 'myapp');
    final destDir = Directory('${tmp.path}/dest');
    final progressSink = StringBuffer();
    final installer =
        LinuxInstaller(appName: 'myapp', shareDir: Directory(tmp.path));
    await installer.install(InstallInput(
      bundlePath: bundle.path,
      appName: 'myapp',
      destDir: destDir.path,
      launcherDir: '${tmp.path}/launchers',
      launcherName: 'myapp.desktop',
      progress: CopyProgress(progressSink),
    ));
    expect(await File('${destDir.path}/data.txt').exists(), isTrue);
    expect(progressSink.toString(), contains('  copying…'));
  });

  test('launcher .desktop written with correct lines', () async {
    final tmp = await _makeTempDir();
    final bundle = await _makeBundle(tmp, 'myapp');
    final destDir = Directory('${tmp.path}/dest');
    final installer =
        LinuxInstaller(appName: 'myapp', shareDir: Directory(tmp.path));
    final result = await installer.install(InstallInput(
      bundlePath: bundle.path,
      appName: 'myapp',
      icon: 'myapp-icon',
      destDir: destDir.path,
      launcherDir: '${tmp.path}/launchers',
      launcherName: 'myapp.desktop',
    ));
    final contents = await File(result.launcherPath!).readAsString();
    expect(contents, contains('Name=myapp'));
    expect(
      contents,
      contains('Exec=${desktopExecArg('${destDir.path}/myapp')}'),
    );
    expect(contents, contains('Icon=${desktopValue('myapp-icon')}'));
  });

  test('no icon → embedded default_icon.png + Icon=absolute path + state file',
      () async {
    final tmp = await _makeTempDir();
    final bundle = await _makeBundle(tmp, 'myapp');
    final destDir = Directory('${tmp.path}/dest');
    final installer =
        LinuxInstaller(appName: 'myapp', shareDir: Directory(tmp.path));
    final result = await installer.install(InstallInput(
      bundlePath: bundle.path,
      appName: 'myapp',
      destDir: destDir.path,
      launcherDir: '${tmp.path}/launchers',
      launcherName: 'myapp.desktop',
    ));
    // The default icon lands inside destDir (post-swap).
    expect(
        await File(p.join(destDir.path, 'default_icon.png')).exists(), isTrue);
    // Icon= points at the absolute post-swap path, routed through desktopValue
    // (which doubles backslashes on Windows), matching the Linux finalize.
    final contents = await File(result.launcherPath!).readAsString();
    expect(
        contents,
        contains(
            'Icon=${desktopValue(p.join(destDir.path, 'default_icon.png'))}'));
    // State file present with expected fields.
    final state = InstallState.tryParse(
        File(p.join(destDir.path, InstallState.fileName)));
    expect(state, isNotNull);
    expect(state!.appName, 'myapp');
    expect(state.binaryName, 'myapp');
    expect(state.icon, p.join(destDir.path, 'default_icon.png'));
    expect(state.destDir, destDir.path);
    expect(state.launcherDir, '${tmp.path}/launchers');
    expect(state.launcherName, 'myapp.desktop');
    expect(state.packageVersion, packageVersion);
  });

  test('configured-but-missing icon warns; Icon keeps the theme name',
      () async {
    final tmp = await _makeTempDir();
    final bundle = await _makeBundle(tmp, 'myapp');
    final destDir = Directory('${tmp.path}/dest');
    final warnings = StringBuffer();
    final installer = LinuxInstaller(
      appName: 'myapp',
      shareDir: Directory(tmp.path),
      logger: AppLogger(level: Level.WARNING, sink: warnings),
    );
    final result = await installer.install(InstallInput(
      bundlePath: bundle.path,
      appName: 'myapp',
      icon: '${tmp.path}/missing-icon.png',
      destDir: destDir.path,
      launcherDir: '${tmp.path}/launchers',
      launcherName: 'myapp.desktop',
    ));
    final contents = await File(result.launcherPath!).readAsString();
    expect(contents,
        contains('Icon=${desktopValue('${tmp.path}/missing-icon.png')}'));
    expect(warnings.toString(), contains('Icon not found'));
  });

  test('Exec uses binaryName when provided; Name keeps appName', () async {
    final tmp = await _makeTempDir();
    final bundle = await _makeBundle(tmp, 'myapp');
    final destDir = Directory('${tmp.path}/dest');
    final installer =
        LinuxInstaller(appName: 'myapp', shareDir: Directory(tmp.path));
    final result = await installer.install(InstallInput(
      bundlePath: bundle.path,
      appName: 'My App Display',
      binaryName: 'my_app_binary',
      destDir: destDir.path,
      launcherDir: '${tmp.path}/launchers',
      launcherName: 'myapp.desktop',
    ));
    final contents = await File(result.launcherPath!).readAsString();
    expect(contents, contains('Name=${desktopValue('My App Display')}'));
    expect(contents,
        contains('Exec=${desktopExecArg('${destDir.path}/my_app_binary')}'));
  });

  test('launcher file is executable', () async {
    final tmp = await _makeTempDir();
    final bundle = await _makeBundle(tmp, 'myapp');
    final installer =
        LinuxInstaller(appName: 'myapp', shareDir: Directory(tmp.path));
    final result = await installer.install(InstallInput(
      bundlePath: bundle.path,
      appName: 'myapp',
      destDir: '${tmp.path}/dest',
      launcherDir: '${tmp.path}/launchers',
      launcherName: 'myapp.desktop',
    ));
    expect(File(result.launcherPath!).statSync().mode & 0x49 != 0, isTrue,
        reason: 'launcher should carry executable bits');
  },
      // POSIX executable bits do not exist on Windows.
      skip: Platform.isWindows ? 'no executable bits on Windows' : null);

  test('stale staging/previous dirs are purged at install start', () async {
    final tmp = await _makeTempDir();
    final bundle = await _makeBundle(tmp, 'myapp');
    final destDir = Directory('${tmp.path}/dest');
    final staleStaging = Directory('${tmp.path}/dest.staging-old')
      ..createSync(recursive: true);
    File('${staleStaging.path}/junk.txt').writeAsStringSync('junk');
    final stalePrevious = Directory('${tmp.path}/dest.previous-old')
      ..createSync(recursive: true);
    File('${stalePrevious.path}/junk.txt').writeAsStringSync('junk');

    final installer =
        LinuxInstaller(appName: 'myapp', shareDir: Directory(tmp.path));
    await installer.install(InstallInput(
      bundlePath: bundle.path,
      appName: 'myapp',
      destDir: destDir.path,
      launcherDir: '${tmp.path}/launchers',
      launcherName: 'myapp.desktop',
    ));

    expect(staleStaging.existsSync(), isFalse);
    expect(stalePrevious.existsSync(), isFalse);
    expect(await File('${destDir.path}/data.txt').exists(), isTrue);
  });

  test('dangerous destDir is rejected (root, home, cwd)', () async {
    final tmp = await _makeTempDir();
    final bundle = await _makeBundle(tmp, 'myapp');
    final installer =
        LinuxInstaller(appName: 'myapp', shareDir: Directory(tmp.path));
    InstallInput inputWithDest(String dest) => InstallInput(
          bundlePath: bundle.path,
          appName: 'myapp',
          destDir: dest,
          launcherDir: '${tmp.path}/launchers',
          launcherName: 'myapp.desktop',
        );

    await expectLater(
        installer.install(inputWithDest('')), throwsA(isA<ArgumentError>()));
    await expectLater(
        installer.install(inputWithDest('/')), throwsA(isA<ArgumentError>()));
    await expectLater(installer.install(inputWithDest(Directory.current.path)),
        throwsA(isA<ArgumentError>()));
    final home = Platform.environment['HOME'];
    if (home != null && home.isNotEmpty) {
      await expectLater(installer.install(inputWithDest(home)),
          throwsA(isA<ArgumentError>()));
    }
  });

  test('isInstalled accepts explicit destDir/launcher overrides', () async {
    final tmp = await _makeTempDir();
    final bundle = await _makeBundle(tmp, 'myapp');
    final shareDir = Directory('${tmp.path}/share');
    final installer = LinuxInstaller(appName: 'myapp', shareDir: shareDir);
    await installer.install(InstallInput(
      bundlePath: bundle.path,
      appName: 'myapp',
      destDir: '${shareDir.path}/custom-dest',
      launcherDir: '${shareDir.path}/applications',
      launcherName: 'custom.desktop',
    ));
    expect(
        await installer.isInstalled(
          destDir: '${shareDir.path}/custom-dest',
          launcherDir: '${shareDir.path}/applications',
          launcherName: 'custom.desktop',
        ),
        isTrue);
    expect(
        await installer.isInstalled(
          destDir: '${shareDir.path}/other-dest',
          launcherDir: '${shareDir.path}/applications',
          launcherName: 'custom.desktop',
        ),
        isFalse);
  });

  test('install copies symlinks as symlinks', () async {
    final tmp = await _makeTempDir();
    final bundle = await _makeBundle(tmp, 'myapp');
    final realFile = File('${bundle.path}/real.txt')
      ..writeAsStringSync('payload-real');
    Link('${bundle.path}/link.txt').createSync(realFile.path);

    final destDir = Directory('${tmp.path}/dest');
    final installer =
        LinuxInstaller(appName: 'myapp', shareDir: Directory(tmp.path));
    await installer.install(InstallInput(
      bundlePath: bundle.path,
      appName: 'myapp',
      destDir: destDir.path,
      launcherDir: '${tmp.path}/launchers',
      launcherName: 'myapp.desktop',
    ));

    final copiedLink = Link('${destDir.path}/link.txt');
    expect(copiedLink.existsSync(), isTrue);
    expect(copiedLink.targetSync(), realFile.path);
    expect(await File('${destDir.path}/real.txt').exists(), isTrue);
    expect(
        await File('${destDir.path}/real.txt').readAsString(), 'payload-real');
  },
      // Creating symlinks requires privileges (or Developer Mode) on Windows.
      skip: Platform.isWindows ? 'symlinks need privileges on Windows' : null);

  test('failed copy leaves existing dest intact (staging swap)', () async {
    final tmp = await _makeTempDir();
    final bundle = await _makeBundle(tmp, 'myapp');
    final destDir = Directory('${tmp.path}/dest');
    final installer =
        LinuxInstaller(appName: 'myapp', shareDir: Directory(tmp.path));
    final input = InstallInput(
      bundlePath: bundle.path,
      appName: 'myapp',
      destDir: destDir.path,
      launcherDir: '${tmp.path}/launchers',
      launcherName: 'myapp.desktop',
    );
    await installer.install(input);
    // Marker that only exists in the first install.
    await File('${destDir.path}/marker.txt').writeAsString('keep-me');

    // Second install with a missing bundle must fail without touching dest.
    await expectLater(
      installer.install(InstallInput(
        bundlePath: '${tmp.path}/missing-bundle',
        appName: 'myapp',
        destDir: destDir.path,
        launcherDir: '${tmp.path}/launchers',
        launcherName: 'myapp.desktop',
      )),
      throwsA(anything),
    );

    expect(await Directory(destDir.path).exists(), isTrue);
    expect(await File('${destDir.path}/marker.txt').exists(), isTrue);
    expect(await File('${destDir.path}/data.txt').exists(), isTrue);
    // No leftover staging/previous directories.
    final leftovers = Directory(tmp.path)
        .listSync()
        .whereType<Directory>()
        .where((d) =>
            p.basename(d.path).contains('.staging-') ||
            p.basename(d.path).contains('.previous-'))
        .toList();
    expect(leftovers, isEmpty);
  });

  test('isInstalled false before install, true after', () async {
    final tmp = await _makeTempDir();
    final bundle = await _makeBundle(tmp, 'myapp');
    final shareDir = Directory('${tmp.path}/share');
    final installer = LinuxInstaller(appName: 'myapp', shareDir: shareDir);
    expect(await installer.isInstalled(), isFalse);
    await installer.install(InstallInput(
      bundlePath: bundle.path,
      appName: 'myapp',
      destDir: '${shareDir.path}/myapp',
      launcherDir: '${shareDir.path}/applications',
      launcherName: 'myapp.desktop',
    ));
    expect(await installer.isInstalled(), isTrue);
  });

  test('uninstall removes launcher and destDir', () async {
    final tmp = await _makeTempDir();
    final bundle = await _makeBundle(tmp, 'myapp');
    final shareDir = Directory('${tmp.path}/share');
    final installer = LinuxInstaller(appName: 'myapp', shareDir: shareDir);
    final result = await installer.install(InstallInput(
      bundlePath: bundle.path,
      appName: 'myapp',
      destDir: '${shareDir.path}/myapp',
      launcherDir: '${shareDir.path}/applications',
      launcherName: 'myapp.desktop',
    ));
    expect(await File(result.launcherPath!).exists(), isTrue);
    await installer.uninstall();
    expect(await File(result.launcherPath!).exists(), isFalse);
    expect(await Directory('${shareDir.path}/myapp').exists(), isFalse);
  });

  test('config change: rename removes old launcher, writes new one', () async {
    final tmp = await _makeTempDir();
    final bundle = await _makeBundle(tmp, 'myapp');
    final shareDir = Directory('${tmp.path}/share');
    final installer = LinuxInstaller(appName: 'myapp', shareDir: shareDir);
    final destDir = '${shareDir.path}/installed';
    // First install: launcher named after the old app.
    await installer.install(InstallInput(
      bundlePath: bundle.path,
      appName: 'old_app',
      destDir: destDir,
      launcherDir: '${shareDir.path}/applications',
      launcherName: 'old_app.desktop',
    ));
    final oldLauncher = File('${shareDir.path}/applications/old_app.desktop');
    expect(await oldLauncher.exists(), isTrue);

    // Second install in a fresh process with a changed appName (rename): the
    // launcher name changes, so the previous launcher must be removed and the
    // new one written. Dest is unchanged, so the old dest is replaced by swap.
    final renamed = LinuxInstaller(appName: 'new_app', shareDir: shareDir);
    await renamed.install(InstallInput(
      bundlePath: bundle.path,
      appName: 'new_app',
      destDir: destDir,
      launcherDir: '${shareDir.path}/applications',
      launcherName: 'new_app.desktop',
    ));
    expect(await oldLauncher.exists(), isFalse);
    expect(await File('${shareDir.path}/applications/new_app.desktop').exists(),
        isTrue);
    expect(await Directory(destDir).exists(), isTrue);
  });

  test('unchanged reinstall deletes nothing extra', () async {
    final tmp = await _makeTempDir();
    final bundle = await _makeBundle(tmp, 'myapp');
    final shareDir = Directory('${tmp.path}/share');
    final installer = LinuxInstaller(appName: 'myapp', shareDir: shareDir);
    final destDir = '${shareDir.path}/myapp';
    final input = InstallInput(
      bundlePath: bundle.path,
      appName: 'myapp',
      destDir: destDir,
      launcherDir: '${shareDir.path}/applications',
      launcherName: 'myapp.desktop',
    );
    await installer.install(input);
    final launcher = File('${shareDir.path}/applications/myapp.desktop');
    expect(await launcher.exists(), isTrue);

    // Same config: the swap replaces the bundle, but no *additional* cleanup
    // runs (no launcher/dest deletion beyond the normal swap).
    final fresh = LinuxInstaller(appName: 'myapp', shareDir: shareDir);
    await fresh.install(input);

    expect(await launcher.exists(), isTrue);
    expect(await File('$destDir/data.txt').exists(), isTrue);
    // No leftover staging/previous directories.
    final leftovers = shareDir
        .listSync()
        .whereType<Directory>()
        .where((d) =>
            p.basename(d.path).contains('.staging-') ||
            p.basename(d.path).contains('.previous-'))
        .toList();
    expect(leftovers, isEmpty);
  });

  test('corrupt state warns and proceeds without deleting', () async {
    final tmp = await _makeTempDir();
    final bundle = await _makeBundle(tmp, 'myapp');
    final shareDir = Directory('${tmp.path}/share');
    final installer = LinuxInstaller(appName: 'myapp', shareDir: shareDir);
    final destDir = '${shareDir.path}/myapp';
    await installer.install(InstallInput(
      bundlePath: bundle.path,
      appName: 'myapp',
      destDir: destDir,
      launcherDir: '${shareDir.path}/applications',
      launcherName: 'myapp.desktop',
    ));
    // Corrupt the state file in place.
    await File('$destDir/${InstallState.fileName}')
        .writeAsString('{corrupt json');
    final launcher = File('${shareDir.path}/applications/myapp.desktop');

    final warnings = StringBuffer();
    final fresh = LinuxInstaller(
      appName: 'myapp',
      shareDir: shareDir,
      logger: AppLogger(level: Level.WARNING, sink: warnings),
    );
    await fresh.install(InstallInput(
      bundlePath: bundle.path,
      appName: 'myapp',
      destDir: destDir,
      launcherDir: '${shareDir.path}/applications',
      launcherName: 'myapp.desktop',
    ));

    expect(await Directory(destDir).exists(), isTrue);
    expect(await launcher.exists(), isTrue);
    expect(warnings.toString(), contains('no readable state'));
  });

  test('failed install after a config change deletes nothing', () async {
    final tmp = await _makeTempDir();
    final bundle = await _makeBundle(tmp, 'myapp');
    final shareDir = Directory('${tmp.path}/share');
    final installer = LinuxInstaller(appName: 'myapp', shareDir: shareDir);
    final destDir = '${shareDir.path}/installed';
    await installer.install(InstallInput(
      bundlePath: bundle.path,
      appName: 'old_app',
      destDir: destDir,
      launcherDir: '${shareDir.path}/applications',
      launcherName: 'old_app.desktop',
    ));
    final oldLauncher = File('${shareDir.path}/applications/old_app.desktop');

    // Rename install with a missing bundle must fail and leave the old
    // launcher + old dest untouched.
    final renamed = LinuxInstaller(appName: 'new_app', shareDir: shareDir);
    await expectLater(
      renamed.install(InstallInput(
        bundlePath: '${tmp.path}/missing-bundle',
        appName: 'new_app',
        destDir: destDir,
        launcherDir: '${shareDir.path}/applications',
        launcherName: 'new_app.desktop',
      )),
      throwsA(anything),
    );
    expect(await oldLauncher.exists(), isTrue,
        reason: 'failed install must not delete the old launcher');
    expect(await Directory(destDir).exists(), isTrue);
  });

  test('uninstall in a fresh process uses the recorded launcher name',
      () async {
    final tmp = await _makeTempDir();
    final bundle = await _makeBundle(tmp, 'myapp');
    final shareDir = Directory('${tmp.path}/share');
    final installer = LinuxInstaller(appName: 'myapp', shareDir: shareDir);
    final destDir = '${shareDir.path}/installed';
    await installer.install(InstallInput(
      bundlePath: bundle.path,
      appName: 'renamed_app',
      destDir: destDir,
      launcherDir: '${shareDir.path}/applications',
      launcherName: 'renamed_app.desktop',
    ));
    final recorded = File('${shareDir.path}/applications/renamed_app.desktop');
    expect(await recorded.exists(), isTrue);

    // A fresh installer (no _lastInput) removes the recorded (old-named)
    // launcher plus the dest.
    final fresh = LinuxInstaller(appName: 'myapp', shareDir: shareDir);
    await fresh.uninstall(destDir: destDir);
    expect(await recorded.exists(), isFalse);
    expect(await Directory(destDir).exists(), isFalse);
  });

  test('uses injected homeDir/shareDir (no real HOME writes)', () async {
    final tmp = await _makeTempDir();
    final homeDir = Directory('${tmp.path}/home')..createSync();
    final shareDir = Directory('${tmp.path}/share');
    final bundle = await _makeBundle(tmp, 'myapp');
    final installer = LinuxInstaller(
      appName: 'myapp',
      homeDir: homeDir,
      shareDir: shareDir,
    );
    expect(installer.homeDir.path, homeDir.path);
    expect(installer.shareDir.path, shareDir.path);
    await installer.install(InstallInput(
      bundlePath: bundle.path,
      appName: 'myapp',
      destDir: '${shareDir.path}/myapp',
      launcherDir: '${shareDir.path}/applications',
      launcherName: 'myapp.desktop',
    ));
    expect(await installer.isInstalled(), isTrue);
  });

  test('linux install without launcher paths is rejected', () async {
    final tmp = await _makeTempDir();
    final bundle = await _makeBundle(tmp, 'myapp');
    final installer =
        LinuxInstaller(appName: 'myapp', shareDir: Directory(tmp.path));
    await expectLater(
      installer.install(InstallInput(
        bundlePath: bundle.path,
        appName: 'myapp',
        destDir: '${tmp.path}/dest',
      )),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('desktop value escaping: backslash doubles, no wrapping', () async {
    final tmp = await _makeTempDir();
    final bundle = await _makeBundle(tmp, 'myapp');
    final destDir = Directory('${tmp.path}/dest');
    final installer =
        LinuxInstaller(appName: r'a\b\app', shareDir: Directory(tmp.path));
    final result = await installer.install(InstallInput(
      bundlePath: bundle.path,
      appName: r'a\b\app',
      destDir: destDir.path,
      launcherDir: '${tmp.path}/launchers',
      launcherName: 'launcher.desktop',
    ));
    final contents = await File(result.launcherPath!).readAsString();
    expect(contents, contains('Name=${desktopValue(r'a\b\app')}'));
    // desktopValue turns `\`→`\\`; the name line carries doubled backslashes.
    expect(contents, contains('Name=a\\\\b\\\\app'));
  });

  test('desktop value escaping: quote char stays literal, no wrapping',
      () async {
    final tmp = await _makeTempDir();
    final bundle = await _makeBundle(tmp, 'myapp');
    final destDir = Directory('${tmp.path}/dest');
    final installer =
        LinuxInstaller(appName: 'app with "', shareDir: Directory(tmp.path));
    final result = await installer.install(InstallInput(
      bundlePath: bundle.path,
      appName: 'app with "',
      destDir: destDir.path,
      launcherDir: '${tmp.path}/launchers',
      launcherName: 'launcher.desktop',
    ));
    final contents = await File(result.launcherPath!).readAsString();
    // Name has no quoting mechanism: the `"` stays literal, unescaped,
    // unwrapped.
    expect(contents, contains('Name=${desktopValue('app with "')}'));
    expect(contents, contains('Name=app with "'));
  });

  test('Exec quoted when dest path has reserved space', () async {
    final tmp = await _makeTempDir();
    final bundle = await _makeBundle(tmp, 'myapp');
    final destDir = Directory('${tmp.path}/dest with space');
    final installer =
        LinuxInstaller(appName: 'myapp', shareDir: Directory(tmp.path));
    final result = await installer.install(InstallInput(
      bundlePath: bundle.path,
      appName: 'myapp',
      destDir: destDir.path,
      launcherDir: '${tmp.path}/launchers',
      launcherName: 'launcher.desktop',
    ));
    final contents = await File(result.launcherPath!).readAsString();
    // Space is reserved → Exec takes the quoted branch; derive the exact
    // line via desktopExecArg so the expectation is platform-independent.
    expect(
      contents,
      contains('Exec=${desktopExecArg('${destDir.path}/myapp')}'),
    );
  });

  test('Exec routes the dest path through desktopExecArg', () async {
    final tmp = await _makeTempDir();
    final bundle = await _makeBundle(tmp, 'myapp');
    final destDir = Directory('${tmp.path}/plaindest');
    final installer =
        LinuxInstaller(appName: 'myapp', shareDir: Directory(tmp.path));
    final result = await installer.install(InstallInput(
      bundlePath: bundle.path,
      appName: 'myapp',
      destDir: destDir.path,
      launcherDir: '${tmp.path}/launchers',
      launcherName: 'launcher.desktop',
    ));
    final contents = await File(result.launcherPath!).readAsString();
    // Whether quoting happens depends on the temp path's reserved chars,
    // which varies by platform; derive the exact Exec line via
    // desktopExecArg so the routing contract is what's asserted.
    expect(
      contents,
      contains('Exec=${desktopExecArg('${destDir.path}/myapp')}'),
    );
  });

  test('desktopExecArg escapes a Windows backslash path exactly once', () {
    expect(desktopExecArg(r'C:\apps\myapp'), '"C:\\\\apps\\\\myapp"');
  });

  test('desktopExecArg escapes backslash + quote exactly once', () {
    expect(desktopExecArg(r'a\b"'), '"a\\\\b\\""');
  });

  group('MacOSInstaller', () {
    test('install copies the .app into applicationsDir and registers it',
        () async {
      final tmp = await _makeTempDir();
      final bundle = _makeAppBundle(tmp, 'myapp');
      final appsDir = Directory('${tmp.path}/Applications');
      final runner = _FakeRunner();
      final installer = MacOSInstaller(
        appName: 'myapp',
        homeDir: Directory(tmp.path),
        applicationsDir: appsDir,
        runner: runner.call,
      );

      final result = await installer.install(InstallInput(
        bundlePath: bundle.path,
        appName: 'myapp',
        // No .app suffix: the installer adds it.
        destDir: '${appsDir.path}/myapp',
      ));

      expect(result.destDir, '${appsDir.path}/myapp.app');
      expect(result.launcherPath, isNull);
      expect(result.wasUpdated, isFalse);
      // The bundle tree landed in the final location.
      expect(
          await File('${appsDir.path}/myapp.app/Contents/MacOS/myapp').exists(),
          isTrue);
      expect(
          await File('${appsDir.path}/myapp.app/Contents/Info.plist').exists(),
          isTrue);
      // Launch Services registration was attempted with the final path.
      expect(runner.sawCall('lsregister', ['-f', '${appsDir.path}/myapp.app']),
          isTrue,
          reason: 'calls: ${runner.calls}');
    });

    test('install writes the InstallState file into the bundle', () async {
      final tmp = await _makeTempDir();
      final bundle = _makeAppBundle(tmp, 'myapp');
      final appsDir = Directory('${tmp.path}/Applications');
      final installer = MacOSInstaller(
        appName: 'myapp',
        homeDir: Directory(tmp.path),
        applicationsDir: appsDir,
        runner: _FakeRunner().call,
      );
      await installer.install(InstallInput(
        bundlePath: bundle.path,
        appName: 'My App',
        binaryName: 'myapp',
        destDir: '${appsDir.path}/myapp',
      ));
      final appPath = '${appsDir.path}/myapp.app';
      final state =
          InstallState.tryParse(File('$appPath/${InstallState.fileName}'));
      expect(state, isNotNull);
      expect(state!.appName, 'My App');
      expect(state.binaryName, 'myapp');
      expect(state.destDir, appPath);
      expect(state.launcherDir, isNull);
      expect(state.launcherName, isNull);
      expect(state.packageVersion, packageVersion);
    });

    test('isInstalled false before install, true after', () async {
      final tmp = await _makeTempDir();
      final bundle = _makeAppBundle(tmp, 'myapp');
      final appsDir = Directory('${tmp.path}/Applications');
      final installer = MacOSInstaller(
        appName: 'myapp',
        homeDir: Directory(tmp.path),
        applicationsDir: appsDir,
        runner: _FakeRunner().call,
      );
      expect(await installer.isInstalled(), isFalse);
      await installer.install(InstallInput(
        bundlePath: bundle.path,
        appName: 'myapp',
        destDir: '${appsDir.path}/myapp',
      ));
      expect(await installer.isInstalled(), isTrue);
    });

    test('icon is copied into the bundle and CFBundleIconFile is set',
        () async {
      final tmp = await _makeTempDir();
      final bundle = _makeAppBundle(tmp, 'myapp');
      final icon = File('${tmp.path}/icon.icns')..writeAsStringSync('icns');
      final appsDir = Directory('${tmp.path}/Applications');
      final runner = _FakeRunner();
      final installer = MacOSInstaller(
        appName: 'myapp',
        homeDir: Directory(tmp.path),
        applicationsDir: appsDir,
        runner: runner.call,
      );

      await installer.install(InstallInput(
        bundlePath: bundle.path,
        appName: 'myapp',
        icon: icon.path,
        destDir: '${appsDir.path}/myapp',
      ));

      expect(
          await File('${appsDir.path}/myapp.app/Contents/Resources/'
                  'AppIcon.icns')
              .exists(),
          isTrue);
      // PlistBuddy ran against the staged bundle's Info.plist (the icon
      // edit is part of the atomic swap); the staging token is dynamic, so
      // match on the stable parts of the call.
      final plistCall = runner.calls.firstWhere(
        (c) => c[0] == '/usr/libexec/PlistBuddy',
        orElse: () => <String>[],
      );
      expect(plistCall, isNotEmpty, reason: 'calls: ${runner.calls}');
      expect(plistCall[1], '-c');
      expect(plistCall[2], 'Set :CFBundleIconFile AppIcon');
      expect(plistCall[3], endsWith('/Contents/Info.plist'));
    });

    test('lsregister/PlistBuddy failures warn but do not fail the install',
        () async {
      final tmp = await _makeTempDir();
      final bundle = _makeAppBundle(tmp, 'myapp');
      final icon = File('${tmp.path}/icon.icns')..writeAsStringSync('icns');
      final appsDir = Directory('${tmp.path}/Applications');
      final warnings = StringBuffer();
      final installer = MacOSInstaller(
        appName: 'myapp',
        homeDir: Directory(tmp.path),
        applicationsDir: appsDir,
        runner: _FakeRunner(fail: true).call,
        logger: AppLogger(level: Level.WARNING, sink: warnings),
      );

      final result = await installer.install(InstallInput(
        bundlePath: bundle.path,
        appName: 'myapp',
        icon: icon.path,
        destDir: '${appsDir.path}/myapp',
      ));

      expect(result.destDir, '${appsDir.path}/myapp.app');
      expect(
          await File('${appsDir.path}/myapp.app/Contents/MacOS/myapp').exists(),
          isTrue);
      expect(warnings.toString(), contains('Launch Services'));
      expect(warnings.toString(), contains('PlistBuddy'));
    });

    test('failed install leaves an existing install intact (staging safety)',
        () async {
      final tmp = await _makeTempDir();
      final bundle = _makeAppBundle(tmp, 'myapp');
      final appsDir = Directory('${tmp.path}/Applications');
      final installer = MacOSInstaller(
        appName: 'myapp',
        homeDir: Directory(tmp.path),
        applicationsDir: appsDir,
        runner: _FakeRunner().call,
      );
      final appPath = '${appsDir.path}/myapp.app';
      await installer.install(InstallInput(
        bundlePath: bundle.path,
        appName: 'myapp',
        destDir: '${appsDir.path}/myapp',
      ));
      // Marker that only exists in the first install.
      await File('$appPath/marker.txt').writeAsString('keep-me');

      // Second install with a missing bundle must fail without touching the
      // existing install.
      await expectLater(
        installer.install(InstallInput(
          bundlePath: '${tmp.path}/missing.app',
          appName: 'myapp',
          destDir: '${appsDir.path}/myapp',
        )),
        throwsA(anything),
      );

      expect(await Directory(appPath).exists(), isTrue);
      expect(await File('$appPath/marker.txt').exists(), isTrue);
      // No leftover staging/previous directories.
      final leftovers = appsDir
          .listSync()
          .whereType<Directory>()
          .where((d) =>
              p.basename(d.path).contains('.staging-') ||
              p.basename(d.path).contains('.previous-'))
          .toList();
      expect(leftovers, isEmpty);
    });

    test('non-.app bundle and dangerous dest are rejected', () async {
      final tmp = await _makeTempDir();
      final notAnApp = Directory('${tmp.path}/plain')..createSync();
      File('${notAnApp.path}/junk.txt').writeAsStringSync('x');
      final appsDir = Directory('${tmp.path}/Applications');
      final installer = MacOSInstaller(
        appName: 'myapp',
        homeDir: Directory(tmp.path),
        applicationsDir: appsDir,
        runner: _FakeRunner().call,
      );

      InstallInput inputWith(String bundle, String dest) => InstallInput(
            bundlePath: bundle,
            appName: 'myapp',
            destDir: dest,
          );

      // A directory without Contents/Info.plist is not a .app bundle.
      await expectLater(
          installer.install(inputWith(notAnApp.path, '${appsDir.path}/myapp')),
          throwsA(isA<ArgumentError>()));
      // Dangerous destinations are rejected.
      await expectLater(
          installer.install(inputWith(_makeAppBundle(tmp, 'myapp').path, '')),
          throwsA(isA<ArgumentError>()));
      await expectLater(
          installer.install(inputWith(_makeAppBundle(tmp, 'myapp').path, '/')),
          throwsA(isA<ArgumentError>()));
      final home = Platform.environment['HOME'];
      if (home != null && home.isNotEmpty) {
        await expectLater(
            installer
                .install(inputWith(_makeAppBundle(tmp, 'myapp').path, home)),
            throwsA(isA<ArgumentError>()));
      }
    });

    test('uninstall removes the .app and unregisters it', () async {
      final tmp = await _makeTempDir();
      final bundle = _makeAppBundle(tmp, 'myapp');
      final appsDir = Directory('${tmp.path}/Applications');
      final runner = _FakeRunner();
      final installer = MacOSInstaller(
        appName: 'myapp',
        homeDir: Directory(tmp.path),
        applicationsDir: appsDir,
        runner: runner.call,
      );
      await installer.install(InstallInput(
        bundlePath: bundle.path,
        appName: 'myapp',
        destDir: '${appsDir.path}/myapp',
      ));
      expect(await Directory('${appsDir.path}/myapp.app').exists(), isTrue);

      await installer.uninstall();

      expect(await Directory('${appsDir.path}/myapp.app').exists(), isFalse);
      expect(runner.sawCall('lsregister', ['-u', '${appsDir.path}/myapp.app']),
          isTrue,
          reason: 'calls: ${runner.calls}');
    });

    test('uses injected homeDir/applicationsDir (no real HOME writes)',
        () async {
      final tmp = await _makeTempDir();
      final homeDir = Directory('${tmp.path}/home')..createSync();
      final appsDir = Directory('${tmp.path}/apps');
      final bundle = _makeAppBundle(tmp, 'myapp');
      final installer = MacOSInstaller(
        appName: 'myapp',
        homeDir: homeDir,
        applicationsDir: appsDir,
        runner: _FakeRunner().call,
      );
      expect(installer.homeDir.path, homeDir.path);
      expect(installer.applicationsDir.path, appsDir.path);
      await installer.install(InstallInput(
        bundlePath: bundle.path,
        appName: 'myapp',
        destDir: '${appsDir.path}/myapp',
      ));
      expect(await installer.isInstalled(), isTrue);
    });
  });

  group('WindowsInstaller', () {
    test(
        'install copies the bundle tree (incl. data\\) and writes the shortcut',
        () async {
      final tmp = await _makeTempDir();
      final bundle = _makeWindowsBundle(tmp, 'myapp');
      final startMenu = Directory(p.join(tmp.path, 'StartMenu'));
      final destDir = p.join(tmp.path, 'dest');
      final runner = _FakePsRunner();
      final installer = WindowsInstaller(
        appName: 'myapp',
        localAppDataDir: Directory(tmp.path),
        startMenuDir: startMenu,
        runner: runner.call,
      );

      final result = await installer.install(InstallInput(
        bundlePath: bundle.path,
        appName: 'myapp',
        destDir: destDir,
      ));

      expect(result.destDir, destDir);
      expect(result.wasUpdated, isFalse);
      expect(await File(p.join(destDir, 'myapp.exe')).exists(), isTrue);
      expect(await File(p.join(destDir, 'data', 'app.so')).exists(), isTrue);

      // powershell ran with the expected shape and script.
      expect(runner.calls, hasLength(1));
      final call = runner.calls.single;
      expect(call[0], 'powershell');
      expect(call[1], '-NoProfile');
      expect(call[2], '-NonInteractive');
      expect(call[3], '-EncodedCommand');
      final script = _decodeEncodedCommand(call[4]);
      final lnk = p.join(startMenu.path, 'myapp.lnk');
      expect(script, contains('WScript.Shell'));
      expect(script, contains("CreateShortcut('$lnk')"));
      expect(
          script, contains("TargetPath = '${p.join(destDir, 'myapp.exe')}'"));
      expect(script, contains("WorkingDirectory = '$destDir'"));
      expect(script,
          contains("IconLocation = '${p.join(destDir, 'myapp.exe')},0'"));

      expect(result.launcherPath, lnk);
      expect(await File(lnk).exists(), isTrue);
    });

    test('.ico icon is copied to destDir, referenced by shortcut + state file',
        () async {
      final tmp = await _makeTempDir();
      final bundle = _makeWindowsBundle(tmp, 'myapp');
      final startMenu = Directory(p.join(tmp.path, 'StartMenu'));
      final destDir = p.join(tmp.path, 'dest');
      final ico = File(p.join(tmp.path, 'app-icon.ico'))
        ..writeAsStringSync('ico');
      final runner = _FakePsRunner();
      final installer = WindowsInstaller(
        appName: 'myapp',
        localAppDataDir: Directory(tmp.path),
        startMenuDir: startMenu,
        runner: runner.call,
      );
      await installer.install(InstallInput(
        bundlePath: bundle.path,
        appName: 'myapp',
        icon: ico.path,
        destDir: destDir,
      ));
      // The ico landed inside destDir.
      expect(await File(p.join(destDir, 'app-icon.ico')).exists(), isTrue);
      final script = _decodeEncodedCommand(runner.calls.single[4]);
      expect(script,
          contains("IconLocation = '${p.join(destDir, 'app-icon.ico')},0'"));
      // State file present with the resolved ico path.
      final state =
          InstallState.tryParse(File(p.join(destDir, InstallState.fileName)));
      expect(state, isNotNull);
      expect(state!.icon, p.join(destDir, 'app-icon.ico'));
      expect(state.destDir, destDir);
      expect(state.appName, 'myapp');
      expect(state.packageVersion, packageVersion);
    });

    test('non-.ico icon warns and shortcut keeps exe,0', () async {
      final tmp = await _makeTempDir();
      final bundle = _makeWindowsBundle(tmp, 'myapp');
      final warnings = StringBuffer();
      final runner = _FakePsRunner();
      final installer = WindowsInstaller(
        appName: 'myapp',
        localAppDataDir: Directory(tmp.path),
        startMenuDir: Directory(p.join(tmp.path, 'StartMenu')),
        runner: runner.call,
        logger: AppLogger(level: Level.WARNING, sink: warnings),
      );
      final destDir = p.join(tmp.path, 'dest');
      final png = File(p.join(tmp.path, 'icon.png'))..writeAsStringSync('png');
      await installer.install(InstallInput(
        bundlePath: bundle.path,
        appName: 'myapp',
        icon: png.path,
        destDir: destDir,
      ));
      final script = _decodeEncodedCommand(runner.calls.single[4]);
      expect(script,
          contains("IconLocation = '${p.join(destDir, 'myapp.exe')},0'"));
      expect(warnings.toString(), contains('.ico'));
      // State records no icon (resolved null for non-.ico).
      final state =
          InstallState.tryParse(File(p.join(destDir, InstallState.fileName)));
      expect(state, isNotNull);
      expect(state!.icon, isNull);
    });

    test('shortcut targets binaryName+.exe when that file exists', () async {
      final tmp = await _makeTempDir();
      final bundle = _makeWindowsBundle(tmp, 'myapp');
      final startMenu = Directory(p.join(tmp.path, 'StartMenu'));
      final runner = _FakePsRunner();
      final installer = WindowsInstaller(
        appName: 'myapp',
        localAppDataDir: Directory(tmp.path),
        startMenuDir: startMenu,
        runner: runner.call,
      );
      final result = await installer.install(InstallInput(
        bundlePath: bundle.path,
        appName: 'My App',
        binaryName: 'myapp',
        destDir: p.join(tmp.path, 'dest'),
      ));
      final script = _decodeEncodedCommand(runner.calls.single[4]);
      expect(script,
          contains("TargetPath = '${p.join(tmp.path, 'dest', 'myapp.exe')}'"));
      expect(result.launcherPath, isNotNull);
    });

    test(
        'shortcut falls back to the first *.exe when binaryName+.exe is missing',
        () async {
      final tmp = await _makeTempDir();
      final bundle = _makeWindowsBundle(tmp, 'myapp', exe: 'other_app.exe');
      final startMenu = Directory(p.join(tmp.path, 'StartMenu'));
      final runner = _FakePsRunner();
      final installer = WindowsInstaller(
        appName: 'myapp',
        localAppDataDir: Directory(tmp.path),
        startMenuDir: startMenu,
        runner: runner.call,
      );
      await installer.install(InstallInput(
        bundlePath: bundle.path,
        appName: 'myapp',
        binaryName: 'myapp',
        destDir: p.join(tmp.path, 'dest'),
      ));
      final script = _decodeEncodedCommand(runner.calls.single[4]);
      expect(
          script,
          contains(
              "TargetPath = '${p.join(tmp.path, 'dest', 'other_app.exe')}'"));
    });

    test('PowerShell failure warns but install succeeds (launcherPath null)',
        () async {
      final tmp = await _makeTempDir();
      final bundle = _makeWindowsBundle(tmp, 'myapp');
      final warnings = StringBuffer();
      final installer = WindowsInstaller(
        appName: 'myapp',
        localAppDataDir: Directory(tmp.path),
        startMenuDir: Directory(p.join(tmp.path, 'StartMenu')),
        runner: _FakePsRunner(fail: true).call,
        logger: AppLogger(level: Level.WARNING, sink: warnings),
      );
      final result = await installer.install(InstallInput(
        bundlePath: bundle.path,
        appName: 'myapp',
        destDir: p.join(tmp.path, 'dest'),
      ));
      expect(await Directory(p.join(tmp.path, 'dest')).exists(), isTrue);
      expect(result.launcherPath, isNull);
      expect(warnings.toString(), contains('Start Menu shortcut'));
    });

    test('isInstalled false before install, true after; wasUpdated on second',
        () async {
      final tmp = await _makeTempDir();
      final bundle = _makeWindowsBundle(tmp, 'myapp');
      final destDir = p.join(tmp.path, 'dest');
      final installer = WindowsInstaller(
        appName: 'myapp',
        localAppDataDir: Directory(tmp.path),
        startMenuDir: Directory(p.join(tmp.path, 'StartMenu')),
        runner: _FakePsRunner().call,
      );
      expect(await installer.isInstalled(), isFalse);
      final input = InstallInput(
        bundlePath: bundle.path,
        appName: 'myapp',
        destDir: destDir,
      );
      expect((await installer.install(input)).wasUpdated, isFalse);
      expect(await installer.isInstalled(), isTrue);
      expect((await installer.install(input)).wasUpdated, isTrue);
    });

    test('uninstall removes dest and shortcut', () async {
      final tmp = await _makeTempDir();
      final bundle = _makeWindowsBundle(tmp, 'myapp');
      final startMenu = Directory(p.join(tmp.path, 'StartMenu'));
      final destDir = p.join(tmp.path, 'dest');
      final installer = WindowsInstaller(
        appName: 'myapp',
        localAppDataDir: Directory(tmp.path),
        startMenuDir: startMenu,
        runner: _FakePsRunner().call,
      );
      final result = await installer.install(InstallInput(
        bundlePath: bundle.path,
        appName: 'myapp',
        destDir: destDir,
      ));
      expect(await Directory(destDir).exists(), isTrue);
      expect(await File(result.launcherPath!).exists(), isTrue);

      await installer.uninstall();

      expect(await Directory(destDir).exists(), isFalse);
      expect(await File(result.launcherPath!).exists(), isFalse);
    });

    test('bundle without an .exe is rejected', () async {
      final tmp = await _makeTempDir();
      final notABundle = Directory(p.join(tmp.path, 'plain'))
        ..createSync(recursive: true);
      File(p.join(notABundle.path, 'junk.txt')).writeAsStringSync('x');
      final installer = WindowsInstaller(
        appName: 'myapp',
        localAppDataDir: Directory(tmp.path),
        startMenuDir: Directory(p.join(tmp.path, 'StartMenu')),
        runner: _FakePsRunner().call,
      );
      await expectLater(
        installer.install(InstallInput(
          bundlePath: notABundle.path,
          appName: 'myapp',
          destDir: p.join(tmp.path, 'dest'),
        )),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('empty/dangerous destDir is rejected', () async {
      final tmp = await _makeTempDir();
      final bundle = _makeWindowsBundle(tmp, 'myapp');
      final installer = WindowsInstaller(
        appName: 'myapp',
        localAppDataDir: Directory(tmp.path),
        startMenuDir: Directory(p.join(tmp.path, 'StartMenu')),
        runner: _FakePsRunner().call,
      );
      InstallInput inputWithDest(String dest) => InstallInput(
            bundlePath: bundle.path,
            appName: 'myapp',
            destDir: dest,
          );

      await expectLater(
          installer.install(inputWithDest('')), throwsA(isA<ArgumentError>()));
      await expectLater(
          installer.install(inputWithDest('/')), throwsA(isA<ArgumentError>()));
      await expectLater(
          installer.install(inputWithDest(Directory.current.path)),
          throwsA(isA<ArgumentError>()));
      final home = Platform.environment['HOME'];
      if (home != null && home.isNotEmpty) {
        await expectLater(installer.install(inputWithDest(home)),
            throwsA(isA<ArgumentError>()));
      }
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
        if (value != null && value.isNotEmpty) {
          await expectLater(installer.install(inputWithDest(value)),
              throwsA(isA<ArgumentError>()));
        }
      }
    });

    test('case-variant dangerous dest is rejected (Windows)', () async {
      if (!Platform.isWindows) return; // case-insensitive paths: Windows only
      final tmp = await _makeTempDir();
      final bundle = _makeWindowsBundle(tmp, 'myapp');
      final installer = WindowsInstaller(
        appName: 'myapp',
        localAppDataDir: Directory(tmp.path),
        startMenuDir: Directory(p.join(tmp.path, 'StartMenu')),
        runner: _FakePsRunner().call,
      );
      final userProfile = Platform.environment['USERPROFILE'];
      if (userProfile == null || userProfile.isEmpty) return;
      // A case variant of the profile dir (`c:\users\bob` vs `C:\Users\Bob`)
      // must be rejected too.
      final variant = userProfile.toLowerCase();
      if (variant == userProfile) return; // nothing to vary; skip
      await expectLater(
          installer.install(InstallInput(
            bundlePath: bundle.path,
            appName: 'myapp',
            destDir: variant,
          )),
          throwsA(isA<ArgumentError>()));
    });
  });
}
