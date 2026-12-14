import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:flutter_desktop_installer/src/host/platform.dart';
import 'package:flutter_desktop_installer/src/registry/app_registry.dart';
import 'package:test/test.dart';

void main() {
  group('InstalledApp', () {
    test('round-trips through JSON', () {
      final app = InstalledApp(
        appName: 'My App',
        destDir: '/dest/my_app',
        installedAt: '2026-01-01T00:00:00.000Z',
      );
      final roundTripped = InstalledApp.fromJson(app.toJson());
      expect(roundTripped.appName, app.appName);
      expect(roundTripped.destDir, app.destDir);
      expect(roundTripped.installedAt, app.installedAt);
    });

    test('fromJson throws FormatException when a field is missing', () {
      expect(
        () => InstalledApp.fromJson(
            {'appName': 'A', 'destDir': '/d'}), // missing installedAt
        throwsFormatException,
      );
    });
  });

  group('defaultRegistryDirFor', () {
    test('linux ends under the home .local/share dir', () {
      final dir = defaultRegistryDirFor(PlatformKind.linux);
      expect(dir, endsWith('/.local/share/flutter_desktop_installer'));
    });

    test('macos ends under Library/Application Support', () {
      final dir = defaultRegistryDirFor(PlatformKind.macos);
      // defaultRegistryDirFor joins with the host's separator, so normalize
      // to '/' before asserting the cross-platform suffix.
      final normalized = dir.replaceAll(r'\', '/');
      expect(
        normalized,
        endsWith('Library/Application Support/flutter_desktop_installer'),
      );
    });

    test('windows ends with the flutter_desktop_installer subdir', () {
      final dir = defaultRegistryDirFor(PlatformKind.windows);
      expect(dir, endsWith('flutter_desktop_installer'));
      expect(dir, contains(Platform.environment['LOCALAPPDATA'] ?? 'AppData'));
    });
  });

  group('AppRegistry', () {
    AppRegistry tempRegistry() {
      final tmp = Directory.systemTemp.createTempSync('registry_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      return AppRegistry(tmp);
    }

    InstalledApp app(String name) => InstalledApp(
          appName: name,
          destDir: '/dest/$name',
          installedAt: '2026-01-01T00:00:00.000Z',
        );

    test('round-trips and lists sorted by appName', () async {
      final registry = tempRegistry();
      await registry.upsert(app('beta'));
      await registry.upsert(app('alpha'));
      final list = await registry.list();
      expect(list.map((a) => a.appName), ['alpha', 'beta']);
      expect(list[0].destDir, '/dest/alpha');
      expect(list[1].destDir, '/dest/beta');
      expect(list[0].installedAt, '2026-01-01T00:00:00.000Z');
    });

    test('upsert overwrites an existing appName', () async {
      final registry = tempRegistry();
      await registry.upsert(app('app'));
      await registry.upsert(InstalledApp(
        appName: 'app',
        destDir: '/new/dest',
        installedAt: '2026-02-02T00:00:00.000Z',
      ));
      final list = await registry.list();
      expect(list, hasLength(1));
      expect(list.single.destDir, '/new/dest');
    });

    test('remove drops the key and a missing key is a no-op', () async {
      final registry = tempRegistry();
      await registry.upsert(app('app'));
      await registry.remove('app');
      expect(await registry.list(), isEmpty);
      // Missing key: must not throw.
      await registry.remove('never-there');
    });

    test('load of a missing registry dir returns empty', () async {
      final registry = AppRegistry(
        Directory(p.join(
            Directory.systemTemp.createTempSync('gone_').path, 'missing')),
      );
      expect(await registry.list(), isEmpty);
    });

    test('load of corrupt JSON returns empty', () async {
      final registry = tempRegistry();
      registry.dir.createSync(recursive: true);
      File(p.join(registry.dir.path, 'registry.json'))
          .writeAsStringSync('{not valid json');
      expect(await registry.list(), isEmpty);
    });

    test('load skips malformed entries but keeps valid ones', () async {
      final registry = tempRegistry();
      registry.dir.createSync(recursive: true);
      File(p.join(registry.dir.path, 'registry.json')).writeAsStringSync(
        '{"good": {"appName": "good", "destDir": "/d", '
        '"installedAt": "2026-01-01T00:00:00.000Z"}, '
        '"bad": {"appName": "bad"}}',
      );
      final list = await registry.list();
      expect(list.map((a) => a.appName), ['good']);
    });
  });
}
