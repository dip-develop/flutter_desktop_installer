import 'dart:io';

import 'package:flutter_install_app/src/version.dart';
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

void main() {
  test('packageVersion matches pubspec.yaml version', () {
    final doc = loadYaml(File('pubspec.yaml').readAsStringSync()) as YamlMap;
    expect(doc['version'].toString(), packageVersion);
  });
}
