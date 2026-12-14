import 'package:flutter_desktop_installer/src/prerequisites/latest_version.dart';
import 'package:test/test.dart';

void main() {
  group('packageUpdateHint', () {
    test('newer stable version produces a hint', () {
      final hint = packageUpdateHint(
        currentVersion: '0.4.0',
        latestVersion: '0.5.0',
      );
      expect(hint, isNotNull);
      expect(hint, contains('Run: dart install flutter_desktop_installer'));
    });

    test('equal versions produce no hint', () {
      expect(
        packageUpdateHint(currentVersion: '0.4.0', latestVersion: '0.4.0'),
        isNull,
      );
    });

    test('older latest produces no hint', () {
      expect(
        packageUpdateHint(currentVersion: '0.4.0', latestVersion: '0.3.0'),
        isNull,
      );
    });

    test('null latest produces no hint', () {
      expect(
        packageUpdateHint(currentVersion: '0.4.0', latestVersion: null),
        isNull,
      );
    });

    test('pre-release of the same line produces no hint', () {
      expect(
        packageUpdateHint(currentVersion: '0.4.0', latestVersion: '0.4.1-dev'),
        isNull,
      );
    });

    test('unparseable latest produces no hint', () {
      expect(
        packageUpdateHint(
            currentVersion: '0.4.0', latestVersion: 'not-a-version'),
        isNull,
      );
    });
  });

  test('defaultLatestVersionFetcher is fetchLatestVersion', () {
    expect(defaultLatestVersionFetcher, same(fetchLatestVersion));
  });
}
