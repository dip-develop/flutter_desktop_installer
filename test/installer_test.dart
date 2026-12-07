import 'dart:io';

import 'package:flutter_desktop_installer/src/installer/installer.dart';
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
    final contents = await File(result.launcherPath).readAsString();
    expect(contents, contains('Name="myapp"'));
    expect(
        contents, contains('Exec=${_desktopQuoted('${destDir.path}/myapp')}'));
    expect(contents, contains('Icon="myapp-icon"'));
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
    final contents = await File(result.launcherPath).readAsString();
    expect(contents, contains('Name="My App Display"'));
    expect(contents,
        contains('Exec=${_desktopQuoted('${destDir.path}/my_app_binary')}'));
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
    expect(File(result.launcherPath).statSync().mode & 0x49 != 0, isTrue,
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
    expect(await File(result.launcherPath).exists(), isTrue);
    await installer.uninstall();
    expect(await File(result.launcherPath).exists(), isFalse);
    expect(await Directory('${shareDir.path}/myapp').exists(), isFalse);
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
}
