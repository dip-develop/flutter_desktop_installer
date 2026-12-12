import 'dart:convert';
import 'dart:io';

import 'package:flutter_desktop_installer/src/builder/builder.dart';
import 'package:flutter_desktop_installer/src/config/schema.dart';
import 'package:flutter_desktop_installer/src/discovery/project.dart';
import 'package:flutter_desktop_installer/src/host/platform.dart';
import 'package:flutter_desktop_installer/src/pack/archive.dart';
import 'package:flutter_desktop_installer/src/pack/export.dart';
import 'package:flutter_desktop_installer/src/pack/manifest.dart';
import 'package:flutter_desktop_installer/src/pack/payload.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late Directory projectDir;
  late String exePath;
  late FlutterProject project;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('export_test_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    projectDir = Directory('${tmp.path}/project')..createSync();
    exePath = '${tmp.path}/fake_installer';
    File(exePath).writeAsBytesSync([1, 2, 3, 4, 5]);
    project = FlutterProject(
      path: projectDir,
      pubspecFile: File('${projectDir.path}/pubspec.yaml'),
      config: FlutterInstallConfig.defaults,
      appName: 'myapp',
      binaryName: 'myapp',
    );
  });

  Future<ProcessResult> fakeRunner(
    String executable,
    List<String> args, {
    String? workingDirectory,
  }) async {
    final bundle = Directory(
        p.join(projectDir.path, 'build', 'linux', 'x64', 'release', 'bundle'))
      ..createSync(recursive: true);
    File('${bundle.path}/myapp').writeAsStringSync('#!/bin/sh\n');
    File('${bundle.path}/data.txt').writeAsStringSync('payload');
    return ProcessResult(0, 0, '✓ Built ${bundle.path}/myapp (x86_64).\n', '');
  }

  Future<ProcessResult> failingRunner(
    String executable,
    List<String> args, {
    String? workingDirectory,
  }) async {
    return ProcessResult(1, 1, '', 'build exploded');
  }

  test('exports to a custom output path and round-trips the manifest',
      () async {
    final out = StringBuffer();
    final err = StringBuffer();
    final outPath = '${tmp.path}/out/my_installer';

    final code = await exportInstaller(
      project: project,
      platform: PlatformKind.linux,
      buildMode: BuildMode.release,
      outputPath: outPath,
      resolvedExecutable: exePath,
      processRunner: fakeRunner,
      stdout: out,
      stderr: err,
    );

    expect(code, 0, reason: err.toString());
    final output = File(outPath);
    expect(await output.exists(), isTrue);

    // Head is the fake executable bytes.
    final head = File(exePath).readAsBytesSync();
    final bytes = await output.readAsBytes();
    expect(bytes.sublist(0, head.length), head);

    // A valid trailer reports the exact payload length (head + payload + trailer).
    final len = await readTrailer(outPath);
    expect(len, bytes.length - trailerLength - head.length);

    // The payload extracts back to the bundle and manifest.
    final sliced = await slicePayload(outPath, len!);
    final (bundleDir, manifestJson, _) =
        await extractPayload(archiveBytes: sliced, into: tmp);
    final manifest = InstallManifest.fromJson(
        jsonDecode(manifestJson) as Map<String, Object?>);
    expect(manifest.appName, 'myapp');
    expect(manifest.binaryName, 'myapp');
    expect(manifest.platform, 'linux');
    expect(manifest.buildMode, 'release');
    expect(bundleDir, isNotNull);
    expect(
        out.toString(), contains('Exported installer for myapp to $outPath'));
  });

  test('default output path is <project>/dist/<appName>-<platform>-installer',
      () async {
    final out = StringBuffer();
    final err = StringBuffer();
    final code = await exportInstaller(
      project: project,
      platform: PlatformKind.linux,
      buildMode: BuildMode.release,
      resolvedExecutable: exePath,
      processRunner: fakeRunner,
      stdout: out,
      stderr: err,
    );

    final defaultPath =
        p.join(projectDir.path, 'dist', 'myapp-linux-installer');
    expect(code, 0, reason: err.toString());
    expect(await File(defaultPath).exists(), isTrue);
    expect(out.toString(), contains(defaultPath));
  });

  test('build failure returns 70 with stderr', () async {
    final out = StringBuffer();
    final err = StringBuffer();
    final code = await exportInstaller(
      project: project,
      platform: PlatformKind.linux,
      buildMode: BuildMode.release,
      resolvedExecutable: exePath,
      processRunner: failingRunner,
      stdout: out,
      stderr: err,
    );
    expect(code, 70);
    expect(err.toString(), contains('flutter build failed'));
    expect(err.toString(), contains('build exploded'));
  });
}
