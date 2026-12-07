import 'dart:io';
import 'dart:isolate';

import 'package:flutter_desktop_installer/src/version.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

void main() {
  test('packageVersion matches pubspec.yaml version', () async {
    // Resolve the repo root from the package config instead of the process
    // CWD: other suites (e.g. cli_test) change Directory.current while the
    // whole test run is in flight, which would make a relative
    // File('pubspec.yaml') read the wrong file.
    final libUri = await Isolate.resolvePackageUri(Uri.parse(
        'package:flutter_desktop_installer/flutter_desktop_installer.dart'));
    expect(libUri, isNotNull);
    // <repo>/lib/flutter_desktop_installer.dart -> <repo>
    final repoRoot = File.fromUri(libUri!).parent.parent;
    final doc =
        loadYaml(File(p.join(repoRoot.path, 'pubspec.yaml')).readAsStringSync())
            as YamlMap;
    expect(doc['version'].toString(), packageVersion);
  });
}
