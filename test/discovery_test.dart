import 'dart:io';

import 'package:flutter_desktop_installer/src/discovery/project.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

Future<Directory> _makeTempDir() async {
  final dir = await Directory.systemTemp.createTemp('discovery_test_');
  addTearDown(() => dir.delete(recursive: true));
  return dir;
}

Future<void> _writePubspec(Directory dir, String contents) async {
  await File('${dir.path}/pubspec.yaml').writeAsString(contents);
}

void main() {
  test('finds nested project walking up from a subdirectory', () async {
    final root = await _makeTempDir();
    await _writePubspec(root, '''
name: my_app
flutter:
  uses-material-design: true
''');
    final sub = Directory('${root.path}/lib/src/deep')
      ..createSync(recursive: true);

    final project = FlutterProject.find(startDir: sub);
    expect(project, isNotNull);
    expect(project!.path.path, root.path);
    expect(project.pubspecFile.path, p.join(root.path, 'pubspec.yaml'));
  });

  test('returns null when no flutter: section', () async {
    final root = await _makeTempDir();
    await _writePubspec(root, '''
name: plain_package
''');

    final project = FlutterProject.find(startDir: root);
    expect(project, isNull);
  });

  test('returns null when pubspec.yaml absent', () async {
    final root = await _makeTempDir();
    final sub = Directory('${root.path}/a/b')..createSync(recursive: true);

    final project = FlutterProject.find(startDir: sub);
    expect(project, isNull);
  });

  test('parses flutter_desktop_installer section', () async {
    final root = await _makeTempDir();
    await _writePubspec(root, '''
name: my_app
flutter:
  uses-material-design: true
flutter_desktop_installer:
  installFolderName: MyApp
  installPath: /opt/myapp
  appName: Pretty Name
''');

    final project = FlutterProject.find(startDir: root);
    expect(project, isNotNull);
    expect(project!.config.installFolderName, 'MyApp');
    expect(project.config.installPath, '/opt/myapp');
    expect(project.config.appName, 'Pretty Name');
  });

  test('falls back to the legacy flutter_install section', () async {
    final root = await _makeTempDir();
    await _writePubspec(root, '''
name: my_app
flutter:
  uses-material-design: true
flutter_install:
  installFolderName: LegacyApp
''');

    final project = FlutterProject.find(startDir: root);
    expect(project, isNotNull);
    expect(project!.config.installFolderName, 'LegacyApp');
  });

  test('appName falls back to pubspec name, then directory name', () async {
    final root = await _makeTempDir();
    await _writePubspec(root, '''
name: pubspec_name
flutter:
  uses-material-design: true
''');
    var project = FlutterProject.find(startDir: root);
    expect(project!.appName, 'pubspec_name');

    final root2 = await _makeTempDir();
    await _writePubspec(root2, '''
flutter:
  uses-material-design: true
''');
    project = FlutterProject.find(startDir: root2);
    expect(project!.appName, p.basename(root2.path));
  });
}
