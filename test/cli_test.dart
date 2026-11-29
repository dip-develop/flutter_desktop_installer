import 'package:flutter_install_app/flutter_install_app.dart';
import 'package:test/test.dart';

void main() {
  group('CliRunner', () {
    test('--help returns 0', () async {
      final code = await CliRunner().run(['--help']);
      expect(code, 0);
    });

    test('--version returns 0', () async {
      final code = await CliRunner().run(['--version']);
      expect(code, 0);
    });

    test('no command returns 64', () async {
      final code = await CliRunner().run([]);
      expect(code, 64);
    });

    test('unknown command returns 64', () async {
      final code = await CliRunner().run(['bogus']);
      expect(code, 64);
    });
  });
}
