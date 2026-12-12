import 'dart:convert';

import 'package:flutter_desktop_installer/src/pack/manifest.dart';
import 'package:test/test.dart';

void main() {
  const base = InstallManifest(
    appName: 'My App',
    binaryName: 'my_app',
    platform: 'linux',
    buildMode: 'release',
    buildTarget: 'linux',
    installerVersion: '0.3.0',
  );

  test('JSON round-trips all fields', () {
    const manifest = InstallManifest(
      appName: 'My App',
      binaryName: 'my_app',
      icon: 'icon.png',
      platform: 'macos',
      buildMode: 'debug',
      buildTarget: 'macos',
      installFolderName: 'MyFolder',
      installPath: '/opt/myapp',
      dest: '/tmp',
      installerVersion: '0.3.1',
    );

    final decoded = InstallManifest.fromJson(
      jsonDecode(jsonEncode(manifest.toJson())) as Map<String, Object?>,
    );
    expect(decoded.appName, 'My App');
    expect(decoded.binaryName, 'my_app');
    expect(decoded.icon, 'icon.png');
    expect(decoded.platform, 'macos');
    expect(decoded.buildMode, 'debug');
    expect(decoded.buildTarget, 'macos');
    expect(decoded.installFolderName, 'MyFolder');
    expect(decoded.installPath, '/opt/myapp');
    expect(decoded.dest, '/tmp');
    expect(decoded.installerVersion, '0.3.1');
    expect(decoded.schemaVersion, manifestSchemaVersion);
  });

  test('fromJson tolerates a missing schemaVersion', () {
    final map = base.toJson()..remove('schemaVersion');
    final decoded = InstallManifest.fromJson(map);
    expect(decoded.schemaVersion, manifestSchemaVersion);
  });

  test('schemaVersion greater than supported is rejected', () {
    final map = base.toJson()..['schemaVersion'] = manifestSchemaVersion + 1;
    expect(
        () => InstallManifest.fromJson(map), throwsA(isA<FormatException>()));
  });

  test('toConfig maps the config-bearing fields, icon stays off', () {
    const manifest = InstallManifest(
      appName: 'My App',
      binaryName: 'my_app',
      icon: 'icon.png',
      platform: 'windows',
      buildMode: 'release',
      buildTarget: 'windows',
      installFolderName: 'MyFolder',
      installPath: 'C:/apps',
      dest: 'D:/dest',
      installerVersion: '0.3.0',
    );

    final config = manifest.toConfig();
    expect(config.appName, 'My App');
    expect(config.installFolderName, 'MyFolder');
    expect(config.installPath, 'C:/apps');
    expect(config.dest, 'D:/dest');
    expect(config.icon, isNull);
  });

  test('toConfig returns defaults for absent config fields', () {
    final config = base.toConfig();
    expect(config.appName, 'My App');
    expect(config.installFolderName, isNull);
    expect(config.installPath, isNull);
    expect(config.dest, isNull);
    expect(config.icon, isNull);
  });
}
