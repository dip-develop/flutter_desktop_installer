import 'package:flutter_install_app/src/config/schema.dart';
import 'package:test/test.dart';

void main() {
  group('FlutterInstallConfig.resolveDest', () {
    const home = '/home/tester';

    test('default: \$HOME/.local/share/<appName>', () {
      const cfg = FlutterInstallConfig();
      expect(cfg.resolveDest(homeDir: home, appName: 'myapp'),
          '/home/tester/.local/share/myapp');
    });

    test('installFolderName overrides the default folder', () {
      const cfg = FlutterInstallConfig(installFolderName: 'MyApp');
      expect(cfg.resolveDest(homeDir: home, appName: 'myapp'),
          '/home/tester/.local/share/MyApp');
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
      expect(cfg.resolveLauncherDir(homeDir: '/home/tester'),
          '/home/tester/.local/share/applications');
    });
  });
}
