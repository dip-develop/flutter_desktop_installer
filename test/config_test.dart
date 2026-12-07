import 'package:flutter_install_app/src/config/schema.dart';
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
