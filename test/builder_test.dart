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

  test('windows: "✓ Built" line pointing at the exe resolves to Release dir',
      () async {
    final release = Directory(
        p.join(tmp.path, 'build', 'windows', 'x64', 'runner', 'Release'))
      ..createSync(recursive: true);
    File(p.join(release.path, 'my_app.exe')).writeAsStringSync('MZ');
    Future<ProcessResult> runner(
      String executable,
      List<String> args, {
      String? workingDirectory,
    }) async {
      // Separator-agnostic: p.join uses the local separator, so this holds
      // on Windows CI (backslashes) and Linux/macOS CI (forward slashes).
      final built = p.joinAll(
          ['build', 'windows', 'x64', 'runner', 'Release', 'my_app.exe']);
      return ProcessResult(0, 0, 'Compiling...\n✓ Built $built.\n', '');
    }

    final project = makeProject(tmp);
    final result =
        await AppBuilder(runner: runner).build(project, PlatformKind.windows);

    expect(result.success, true);
    expect(p.equals(release.path, result.bundlePath), isTrue);
  });

  test('windows: no built line → probe finds x64/runner/Release', () async {
    final release = Directory(
        p.join(tmp.path, 'build', 'windows', 'x64', 'runner', 'Release'))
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
        await AppBuilder(runner: runner).build(project, PlatformKind.windows);

    expect(result.success, true);
    expect(p.equals(release.path, result.bundlePath), isTrue);
  });

  test('windows: falls back to legacy runner/Release layout', () async {
    final legacy =
        Directory(p.join(tmp.path, 'build', 'windows', 'runner', 'Release'))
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
        await AppBuilder(runner: runner).build(project, PlatformKind.windows);

    expect(result.success, true);
    expect(p.equals(legacy.path, result.bundlePath), isTrue);
  });

  test('debug mode appends --debug and probes the debug bundle', () async {
    final bundle =
        Directory(p.join(tmp.path, 'build', 'linux', 'x64', 'debug', 'bundle'))
          ..createSync(recursive: true);
    List<String>? seenArgs;
    Future<ProcessResult> runner(
      String executable,
      List<String> args, {
      String? workingDirectory,
    }) async {
      seenArgs = args;
      return ProcessResult(0, 0, '', '');
    }

    final project = makeProject(tmp);
    final result = await AppBuilder(runner: runner).build(
      project,
      PlatformKind.linux,
      buildMode: BuildMode.debug,
    );

    expect(seenArgs, ['build', 'linux', '--debug']);
    expect(result.bundlePath, bundle.path);
  });

  test('profile mode appends --profile and probes the profile bundle',
      () async {
    final bundle = Directory(
        p.join(tmp.path, 'build', 'linux', 'x64', 'profile', 'bundle'))
      ..createSync(recursive: true);
    List<String>? seenArgs;
    Future<ProcessResult> runner(
      String executable,
      List<String> args, {
      String? workingDirectory,
    }) async {
      seenArgs = args;
      return ProcessResult(0, 0, '', '');
    }

    final project = makeProject(tmp);
    final result = await AppBuilder(runner: runner).build(
      project,
      PlatformKind.linux,
      buildMode: BuildMode.profile,
    );

    expect(seenArgs, ['build', 'linux', '--profile']);
    expect(result.bundlePath, bundle.path);
  });

  test('windows debug probes the per-arch debug runner dir', () async {
    final release = Directory(
        p.join(tmp.path, 'build', 'windows', 'x64', 'runner', 'Debug'))
      ..createSync(recursive: true);
    Future<ProcessResult> runner(
      String executable,
      List<String> args, {
      String? workingDirectory,
    }) async {
      return ProcessResult(0, 0, '', '');
    }

    final project = makeProject(tmp);
    final result = await AppBuilder(runner: runner).build(
      project,
      PlatformKind.windows,
      buildMode: BuildMode.debug,
    );

    expect(result.success, true);
    expect(p.equals(release.path, result.bundlePath), isTrue);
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
