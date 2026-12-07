import 'dart:io';

import 'package:flutter_desktop_installer/src/config/schema.dart';
import 'package:flutter_desktop_installer/src/host/platform.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  group('FlutterInstallConfig.resolveDest', () {
    const home = '/home/tester';

    test('default: \$HOME/.local/share/<appName>', () {
      const cfg = FlutterInstallConfig();
      expect(
          p.equals('/home/tester/.local/share/myapp',
              cfg.resolveDest(homeDir: home, appName: 'myapp')),
          isTrue);
    });

    test('installFolderName overrides the default folder', () {
      const cfg = FlutterInstallConfig(installFolderName: 'MyApp');
      expect(
          p.equals('/home/tester/.local/share/MyApp',
              cfg.resolveDest(homeDir: home, appName: 'myapp')),
          isTrue);
    });

    test('dest overrides installFolderName', () {
      const cfg = FlutterInstallConfig(
        dest: '/opt/dest',
        installFolderName: 'MyApp',
      );
      expect(cfg.resolveDest(homeDir: home, appName: 'myapp'), '/opt/dest');
    });

    test('installPath overrides everything', () {
      const cfg = FlutterInstallConfig(
        installPath: '/opt/full',
        dest: '/opt/dest',
        installFolderName: 'MyApp',
      );
      expect(cfg.resolveDest(homeDir: home, appName: 'myapp'), '/opt/full');
    });

    test('macos default: \$HOME/Applications/<appName> (no .app suffix)', () {
      const cfg = FlutterInstallConfig();
      expect(
          p.equals(
              '/home/tester/Applications/myapp',
              cfg.resolveDest(
                  homeDir: home,
                  appName: 'myapp',
                  platform: PlatformKind.macos)),
          isTrue);
    });

    test('macos: installPath/dest still win over the platform default', () {
      const cfg = FlutterInstallConfig(installPath: '/opt/full');
      expect(
          cfg.resolveDest(
              homeDir: home, appName: 'myapp', platform: PlatformKind.macos),
          '/opt/full');
      const cfg2 = FlutterInstallConfig(dest: '/opt/dest');
      expect(
          cfg2.resolveDest(
              homeDir: home, appName: 'myapp', platform: PlatformKind.macos),
          '/opt/dest');
    });

    group('windows', () {
      // LOCALAPPDATA presence depends on the CI host: set on windows-latest,
      // unset on linux/macOS (where the $HOME/AppData/Local fallback runs).
      final localAppData = Platform.environment['LOCALAPPDATA'];
      final hasLocalAppData = localAppData != null && localAppData.isNotEmpty;

      test('default: %LOCALAPPDATA%/<appName> when LOCALAPPDATA is set',
          skip: !hasLocalAppData, () {
        const cfg = FlutterInstallConfig();
        expect(
            p.equals(
                p.join(localAppData!, 'myapp'),
                cfg.resolveDest(
                    homeDir: home,
                    appName: 'myapp',
                    platform: PlatformKind.windows)),
            isTrue);
      });

      test('default: \$HOME/AppData/Local/<appName> when LOCALAPPDATA is unset',
          skip: hasLocalAppData, () {
        const cfg = FlutterInstallConfig();
        expect(
            p.equals(
                p.join(home, 'AppData', 'Local', 'myapp'),
                cfg.resolveDest(
                    homeDir: home,
                    appName: 'myapp',
                    platform: PlatformKind.windows)),
            isTrue);
      });

      test('installFolderName overrides the default folder', () {
        const cfg = FlutterInstallConfig(installFolderName: 'MyApp');
        final base =
            hasLocalAppData ? localAppData : p.join(home, 'AppData', 'Local');
        expect(
            p.equals(
                p.join(base, 'MyApp'),
                cfg.resolveDest(
                    homeDir: home,
                    appName: 'myapp',
                    platform: PlatformKind.windows)),
            isTrue);
      });

      test('dest overrides installFolderName', () {
        const cfg = FlutterInstallConfig(
          dest: 'D:/dest',
          installFolderName: 'MyApp',
        );
        expect(
            cfg.resolveDest(
                homeDir: home,
                appName: 'myapp',
                platform: PlatformKind.windows),
            'D:/dest');
      });

      test('installPath overrides everything', () {
        const cfg = FlutterInstallConfig(
          installPath: 'D:/full',
          dest: 'D:/dest',
          installFolderName: 'MyApp',
        );
        expect(
            cfg.resolveDest(
                homeDir: home,
                appName: 'myapp',
                platform: PlatformKind.windows),
            'D:/full');
      });
    });

    test('platform defaults to linux', () {
      const cfg = FlutterInstallConfig();
      expect(
          p.equals('/home/tester/.local/share/myapp',
              cfg.resolveDest(homeDir: home, appName: 'myapp')),
          isTrue);
    });
  });

  group('FlutterInstallConfig.fromYaml', () {
    test('prefers flutter_desktop_installer over the legacy key', () {
      final cfg = FlutterInstallConfig.fromYaml({
        'flutter_desktop_installer': {'appName': 'New'},
        'flutter_install': {'appName': 'Legacy'},
      });
      expect(cfg.appName, 'New');
    });

    test('falls back to the legacy flutter_install key', () {
      final cfg = FlutterInstallConfig.fromYaml({
        'flutter_install': {'appName': 'Legacy'},
      });
      expect(cfg.appName, 'Legacy');
    });
  });

  group('FlutterInstallConfig.resolveLauncherDir', () {
    test('is \$HOME/.local/share/applications', () {
      const cfg = FlutterInstallConfig();
      expect(
          p.equals('/home/tester/.local/share/applications',
              cfg.resolveLauncherDir(homeDir: '/home/tester')),
          isTrue);
    });
  });
}
