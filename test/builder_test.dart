import 'dart:io';

import 'package:flutter_desktop_installer/src/builder/builder.dart';
import 'package:flutter_desktop_installer/src/config/schema.dart';
import 'package:flutter_desktop_installer/src/discovery/project.dart';
import 'package:flutter_desktop_installer/src/host/platform.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  FlutterProject makeProject(Directory dir) {
    final pubspec = File('${dir.path}/pubspec.yaml')
      ..writeAsStringSync('flutter:\n  uses-material-design: true\n');
    return FlutterProject(
      path: dir,
      pubspecFile: pubspec,
      config: FlutterInstallConfig.defaults,
      appName: 'test_app',
    );
  }

  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('builder_test_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('happy path: args and workingDirectory, linux bundle path', () async {
    String? seenExe;
    List<String>? seenArgs;
    String? seenCwd;
    Future<ProcessResult> runner(
      String executable,
      List<String> args, {
      String? workingDirectory,
    }) async {
      seenExe = executable;
      seenArgs = args;
      seenCwd = workingDirectory;
      return ProcessResult(0, 0, 'Building...', '');
    }

    final project = makeProject(tmp);
    final result =
        await AppBuilder(runner: runner).build(project, PlatformKind.linux);

    expect(seenExe, 'flutter');
    expect(seenArgs, ['build', 'linux']);
    expect(seenCwd, project.path.path);
    expect(result.success, true);
    expect(result.stdout, 'Building...');
    expect(result.stderr, '');
    // No "✓ Built" line and nothing on disk: canonical release path.
    expect(result.bundlePath,
        p.join(tmp.path, 'build', 'linux', 'x64', 'release', 'bundle'));
  });

  test('"✓ Built" line resolves bundlePath (relative dir form)', () async {
    final bundle =
        Directory(p.join(tmp.path, 'build', 'linux', 'x64', 'debug', 'bundle'))
          ..createSync(recursive: true);
    Future<ProcessResult> runner(
      String executable,
      List<String> args, {
      String? workingDirectory,
    }) async {
      return ProcessResult(0, 0,
          'Compiling...\n✓ Built build/linux/x64/debug/bundle (x86_64).\n', '');
    }

    final project = makeProject(tmp);
    final result =
        await AppBuilder(runner: runner).build(project, PlatformKind.linux);

    expect(result.success, true);
    // The "✓ Built" line carries forward slashes; compare separator-
    // agnostic so the assertion holds on Windows too.
    expect(p.equals(bundle.path, result.bundlePath), isTrue);
  });

  test('"✓ Built" line pointing at the binary resolves to the bundle dir',
      () async {
    final bundle = Directory(
        p.join(tmp.path, 'build', 'linux', 'x64', 'release', 'bundle'))
      ..createSync(recursive: true);
    File('${bundle.path}/my_app').writeAsStringSync('#!/bin/sh\n');
    Future<ProcessResult> runner(
      String executable,
      List<String> args, {
      String? workingDirectory,
    }) async {
      return ProcessResult(
          0, 0, '✓ Built ${bundle.path}/my_app (x86_64).\n', '');
    }

    final project = makeProject(tmp);
    final result =
        await AppBuilder(runner: runner).build(project, PlatformKind.linux);

    expect(result.bundlePath, bundle.path);
  });

  test('probes conventional locations when no "✓ Built" line', () async {
    final bundle = Directory(
        p.join(tmp.path, 'build', 'linux', 'x64', 'release', 'bundle'))
      ..createSync(recursive: true);
    Future<ProcessResult> runner(
      String executable,
      List<String> args, {
      String? workingDirectory,
    }) async {
      return ProcessResult(0, 0, '', '');
    }

    final project = makeProject(tmp);
    final result =
        await AppBuilder(runner: runner).build(project, PlatformKind.linux);

    expect(result.bundlePath, bundle.path);
  });

  test('failure: exit 1 → success false, stderr captured', () async {
    Future<ProcessResult> runner(
      String executable,
      List<String> args, {
      String? workingDirectory,
    }) async {
      return ProcessResult(1, 1, '', 'build failed');
    }

    final project = makeProject(tmp);
    final result =
        await AppBuilder(runner: runner).build(project, PlatformKind.macos);

    expect(result.success, false);
    expect(result.stderr, 'build failed');
    expect(
        result.bundlePath,
        p.join(tmp.path, 'build', 'macos', 'Build', 'Products', 'Release',
            'test_app.app'));
  });
}
