import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../discovery/project.dart';
import '../host/platform.dart';
import '../prerequisites/doctor.dart';

/// Outcome of a [AppBuilder.build] invocation.
class BuildResult {
  /// Creates a result with the given fields.
  const BuildResult({
    required this.bundlePath,
    required this.stdout,
    required this.stderr,
    required this.success,
  });

  /// Path to the built bundle.
  final String bundlePath;

  /// Standard output captured from the build process.
  final String stdout;

  /// Standard error captured from the build process.
  final String stderr;

  /// `true` if the build exited with code 0.
  final bool success;
}

/// Flutter build configuration mode. Release is the default; `debug` and
/// `profile` are passed through as explicit flags since `flutter build` already
/// defaults to release.
enum BuildMode {
  release,
  debug,
  profile;

  /// Flag appended to `flutter build <target>`; null for [BuildMode.release]
  /// because release is the CLI default and would otherwise change the
  /// invocation shape seen by existing callers.
  String? get flag => switch (this) {
        BuildMode.release => null,
        BuildMode.debug => '--debug',
        BuildMode.profile => '--profile',
      };

  /// macOS product folder (capitalized), matching Flutter's output layout.
  String get macosProduct => switch (this) {
        BuildMode.release => 'Release',
        BuildMode.debug => 'Debug',
        BuildMode.profile => 'Profile',
      };
}

/// Builds a Flutter desktop app bundle.
class AppBuilder {
  /// Creates an [AppBuilder]. Optionally injects a [runner] for testing;
  /// defaults to [defaultRunner].
  AppBuilder({ProcessRunner? runner}) : _runner = runner ?? defaultRunner;

  final ProcessRunner _runner;

  /// Runs `flutter build <target>` for [project] on [platform].
  ///
  /// [BuildResult.bundlePath] is resolved from the "✓ Built ..." line in the
  /// build stdout when present, otherwise by probing the conventional output
  /// locations ([_probeCandidates]); if neither yields an existing path, the
  /// canonical release path is returned so callers still get a stable value.
  ///
  /// Never throws: on any failure, returns a [BuildResult] with
  /// [BuildResult.success] false.
  Future<BuildResult> build(
    FlutterProject project,
    PlatformKind platform, {
    BuildMode buildMode = BuildMode.release,
    ProcessRunner? runner,
  }) async {
    final effective = runner ?? _runner;
    final target = platform.buildTarget;
    final args = ['build', target, if (buildMode.flag != null) buildMode.flag!];
    try {
      final result = await effective(
        'flutter',
        args,
        workingDirectory: project.path.path,
      );
      final stdout = result.stdout.toString();
      final stderr = result.stderr.toString();
      final success = result.exitCode == 0;
      return BuildResult(
        bundlePath: _resolveBundlePath(project, platform, stdout, buildMode),
        stdout: stdout,
        stderr: stderr,
        success: success,
      );
    } catch (e) {
      return BuildResult(
        bundlePath: _resolveBundlePath(project, platform, '', buildMode),
        stdout: '',
        stderr: e.toString(),
        success: false,
      );
    }
  }

  /// Resolves the built bundle path: parses the "✓ Built ..." line from
  /// [stdout] when present, else probes [_probeCandidates], else returns the
  /// canonical fallback path.
  String _resolveBundlePath(
    FlutterProject project,
    PlatformKind platform,
    String stdout,
    BuildMode buildMode,
  ) {
    final built = _parseBuiltLine(stdout);
    if (built != null) {
      final path =
          p.isAbsolute(built) ? built : p.join(project.path.path, built);
      // The line usually points at the executable inside the bundle;
      // prefer the bundle directory when the path is a file.
      if (Directory(path).existsSync()) return path;
      if (File(path).existsSync()) {
        // macOS: the line may point at the executable inside the bundle;
        // walk up to the enclosing `.app` directory when present.
        if (platform == PlatformKind.macos) {
          var dir = Directory(path).parent;
          while (dir.path != dir.parent.path) {
            if (dir.path.endsWith('.app')) return dir.path;
            dir = dir.parent;
          }
        }
        return p.dirname(path);
      }
    }
    for (final candidate in _probeCandidates(project, platform, buildMode)) {
      if (Directory(candidate).existsSync()) return candidate;
    }
    return _fallbackBundlePath(project, platform, buildMode);
  }

  /// Extracts the path from a "✓ Built `<path>` ..." stdout line, if present.
  String? _parseBuiltLine(String stdout) {
    for (final line in const LineSplitter().convert(stdout)) {
      final trimmed = line.trim();
      const prefix = '✓ Built ';
      if (!trimmed.startsWith(prefix)) continue;
      var rest = trimmed.substring(prefix.length).trim();
      // Strip a trailing " (x86_64)." / " (arm64)." marker, then the period.
      rest = rest
          .replaceAll(RegExp(r'\s*\([^)]*\)\.?\s*$'), '')
          .replaceAll(RegExp(r'\.\s*$'), '')
          .trim();
      if (rest.isEmpty) continue;
      return rest;
    }
    return null;
  }

  /// Conventional bundle locations to probe, most likely first, for [buildMode].
  List<String> _probeCandidates(
    FlutterProject project,
    PlatformKind platform,
    BuildMode buildMode,
  ) {
    final build = p.join(project.path.path, 'build');
    final modeDir = buildMode.name;
    switch (platform) {
      case PlatformKind.linux:
        return [
          p.join(build, 'linux', 'x64', modeDir, 'bundle'),
        ];
      case PlatformKind.macos:
        return [
          p.join(build, 'macos', 'Build', 'Products', buildMode.macosProduct,
              '${project.appName}.app'),
        ];
      case PlatformKind.windows:
        // `flutter build windows` emits into the per-architecture
        // x64/runner/<Mode> directory; pre-arch Flutter used runner/<Mode>.
        final mode = buildMode.macosProduct;
        return [
          p.join(build, 'windows', 'x64', 'runner', mode),
          p.join(build, 'windows', 'runner', mode),
        ];
    }
  }

  /// Canonical bundle path for [buildMode], used when nothing else resolves.
  String _fallbackBundlePath(
    FlutterProject project,
    PlatformKind platform,
    BuildMode buildMode,
  ) {
    final build = p.join(project.path.path, 'build');
    switch (platform) {
      case PlatformKind.linux:
        return p.join(build, 'linux', 'x64', buildMode.name, 'bundle');
      case PlatformKind.macos:
        return p.join(build, 'macos', 'Build', 'Products',
            buildMode.macosProduct, '${project.appName}.app');
      case PlatformKind.windows:
        return p.join(
            build, 'windows', 'x64', 'runner', buildMode.macosProduct);
    }
  }
}
