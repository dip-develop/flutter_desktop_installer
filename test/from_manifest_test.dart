import 'dart:io';

import 'package:flutter_desktop_installer/src/installer/installer.dart';
import 'package:flutter_desktop_installer/src/pack/from_manifest.dart';
import 'package:flutter_desktop_installer/src/pack/manifest.dart';
import 'package:test/test.dart';

/// Subclasses [LinuxInstaller] so it passes the `is LinuxInstaller` check the
/// runner uses to decide whether to set launcher dir/name, while capturing the
/// [InstallInput] instead of doing a real install.
class _CapturingLinuxInstaller extends LinuxInstaller {
  _CapturingLinuxInstaller({required super.appName, required super.shareDir});

  InstallInput? lastInput;
  Object? throwOnInstall;

  @override
  Future<InstallResult> install(InstallInput input) async {
    lastInput = input;
    if (throwOnInstall != null) throw throwOnInstall!;
    return InstallResult(destDir: input.destDir, wasUpdated: false);
  }
}

/// Plain fake installer for non-Linux manifests.
class _CapturingInstaller implements DesktopInstaller {
  _CapturingInstaller(this.appName);
  final String appName;
  InstallInput? lastInput;
  Object? throwOnInstall;

  @override
  Future<bool> isInstalled(
      {String? destDir, String? launcherDir, String? launcherName}) async {
    return false;
  }

  @override
  Future<InstallResult> install(InstallInput input) async {
    lastInput = input;
    if (throwOnInstall != null) throw throwOnInstall!;
    return InstallResult(destDir: input.destDir, wasUpdated: false);
  }

  @override
  Future<void> uninstall({String? destDir}) async {}
}

InstallManifest _manifest({
  required String platform,
  required String buildTarget,
  required String destPath,
}) =>
    InstallManifest(
      appName: 'myapp',
      binaryName: 'myapp',
      platform: platform,
      buildMode: 'release',
      buildTarget: buildTarget,
      installPath: destPath,
      installerVersion: '0.3.0',
    );

void main() {
  late Directory tmp;
  late String bundlePath;
  late String destPath;
  late Directory shareDir;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('from_manifest_test_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    bundlePath = '${tmp.path}/bundle';
    Directory(bundlePath).createSync();
    destPath = '${tmp.path}/dest';
    shareDir = Directory('${tmp.path}/share');
  });

  test('Linux manifest: resolves destDir and sets launcher dir/name', () async {
    final manifest =
        _manifest(platform: 'linux', buildTarget: 'linux', destPath: destPath);

    final out = StringBuffer();
    final err = StringBuffer();
    final installer =
        _CapturingLinuxInstaller(appName: 'myapp', shareDir: shareDir);
    final code = await runInstallerFromManifest(
      manifest: manifest,
      bundlePath: bundlePath,
      installerFactory: (name) {
        expect(name, 'myapp');
        return installer;
      },
      stdout: out,
      stderr: err,
    );

    expect(code, 0);
    expect(installer.lastInput!.destDir, destPath);
    expect(installer.lastInput!.bundlePath, bundlePath);
    expect(installer.lastInput!.appName, 'myapp');
    expect(installer.lastInput!.binaryName, 'myapp');
    expect(installer.lastInput!.launcherDir, '${shareDir.path}/applications');
    expect(installer.lastInput!.launcherName, 'myapp.desktop');
    expect(out.toString(), contains('Installed myapp'));
  });

  test('non-Linux manifest: launcher dir/name stay null', () async {
    final manifest =
        _manifest(platform: 'macos', buildTarget: 'macos', destPath: destPath);

    final out = StringBuffer();
    final err = StringBuffer();
    final installer = _CapturingInstaller('myapp');
    final code = await runInstallerFromManifest(
      manifest: manifest,
      bundlePath: bundlePath,
      installerFactory: (_) => installer,
      stdout: out,
      stderr: err,
    );

    expect(code, 0);
    expect(installer.lastInput!.destDir, destPath);
    expect(installer.lastInput!.launcherDir, isNull);
    expect(installer.lastInput!.launcherName, isNull);
  });

  test('install failure returns 70', () async {
    final manifest =
        _manifest(platform: 'linux', buildTarget: 'linux', destPath: destPath);

    final out = StringBuffer();
    final err = StringBuffer();
    final installer =
        _CapturingLinuxInstaller(appName: 'myapp', shareDir: shareDir)
          ..throwOnInstall = StateError('boom');
    final code = await runInstallerFromManifest(
      manifest: manifest,
      bundlePath: bundlePath,
      installerFactory: (_) => installer,
      stdout: out,
      stderr: err,
    );

    expect(code, 70);
    expect(err.toString(), contains('install failed'));
  });
}
