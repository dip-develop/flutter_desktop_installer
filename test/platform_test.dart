import 'package:flutter_desktop_installer/src/host/platform.dart';
import 'package:test/test.dart';

void main() {
  group('PlatformKind.forOperatingSystem', () {
    test(
        'maps linux',
        () => expect(
            PlatformKind.forOperatingSystem('linux'), PlatformKind.linux));
    test(
        'maps macos',
        () => expect(
            PlatformKind.forOperatingSystem('macos'), PlatformKind.macos));
    test(
        'maps windows',
        () => expect(
            PlatformKind.forOperatingSystem('windows'), PlatformKind.windows));
    test('throws on unknown', () {
      expect(() => PlatformKind.forOperatingSystem('freebsd'),
          throwsUnsupportedError);
    });
  });

  group('defaultDestFor', () {
    test('linux ends with /.local/share/<appName>', () {
      expect(defaultDestFor(PlatformKind.linux, 'my_app'),
          endsWith('/.local/share/my_app'));
    });
    test('macos ends with /Applications/<appName>.app', () {
      expect(defaultDestFor(PlatformKind.macos, 'my_app'),
          endsWith('/Applications/my_app.app'));
    });
    test('windows contains appName', () {
      expect(
          defaultDestFor(PlatformKind.windows, 'my_app'), contains('my_app'));
    });
  });
}
