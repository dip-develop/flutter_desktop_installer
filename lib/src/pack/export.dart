import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../builder/builder.dart';
import '../discovery/project.dart';
import '../host/platform.dart';
import '../prerequisites/doctor.dart';
import '../version.dart';
import 'archive.dart';
import 'manifest.dart';
import 'payload.dart';

/// Builds the app for [platform], packages its bundle and icon into a
/// self-extracting payload, and appends that payload (plus trailer) to a copy
/// of the running installer executable at [outputPath].
///
/// Returns 0 on success, 70 when the build fails. [outputPath] defaults to
/// `<project>/dist/<appName>-<platform>-installer`. [resolvedExecutable]
/// overrides the executable whose bytes form the installer head (defaults to
/// the running `Platform.resolvedExecutable`, symbolic links resolved);
/// [processRunner] is the injectable build runner (defaults to
/// [defaultRunner]). On success prints `Exported installer for ...`.
Future<int> exportInstaller({
  required FlutterProject project,
  required PlatformKind platform,
  required BuildMode buildMode,
  String? outputPath,
  String? resolvedExecutable,
  ProcessRunner? processRunner,
  required StringSink stdout,
  required StringSink stderr,
}) async {
  final builder = AppBuilder(runner: processRunner);
  final result = await builder.build(project, platform, buildMode: buildMode);
  if (!result.success) {
    stderr.writeln('Error: flutter build failed');
    if (result.stderr.isNotEmpty) stderr.writeln(result.stderr);
    return 70;
  }

  final config = project.config;
  final iconPath = _resolveIcon(config.icon, project.path.path);
  final iconFile =
      iconPath != null && File(iconPath).existsSync() ? iconPath : null;
  final manifest = InstallManifest(
    appName: project.appName,
    binaryName: project.binaryName ?? project.appName,
    platform: platform.name,
    buildMode: buildMode.name,
    buildTarget: platform.buildTarget,
    installerVersion: packageVersion,
    icon: iconFile != null ? p.basename(iconFile) : null,
    installFolderName: config.installFolderName,
    installPath: config.installPath,
    dest: config.dest,
  );

  final tarGz = await buildPayloadArchive(
    bundlePath: result.bundlePath,
    iconPath: iconFile,
    manifestJson: jsonEncode(manifest.toJson()),
  );

  final exePath = _resolveExecutable(resolvedExecutable);
  final outPath = outputPath ??
      p.join(project.path.path, 'dist',
          '${project.appName}-${platform.name}-installer');
  final out = File(outPath);
  out.parent.createSync(recursive: true);
  await File(exePath).copy(outPath);
  await appendPayload(outputPath: outPath, payloadBytes: tarGz);

  final mb = (await out.length() / (1024 * 1024)).toStringAsFixed(1);
  stdout.writeln(
      'Exported installer for ${project.appName} to $outPath ($mb MB)');
  return 0;
}

/// Resolves [icon] against [projectPath]: absolute paths pass through
/// unchanged, relative paths are joined to the project root.
String? _resolveIcon(String? icon, String projectPath) {
  if (icon == null) return null;
  return p.isAbsolute(icon) ? icon : p.join(projectPath, icon);
}

/// Returns the real path of the running executable: [resolvedExecutable] when
/// given, else [Platform.resolvedExecutable], with symbolic links resolved.
String _resolveExecutable(String? resolvedExecutable) {
  final path = resolvedExecutable ?? Platform.resolvedExecutable;
  final file = File(path);
  try {
    return file.resolveSymbolicLinksSync();
  } catch (_) {
    return file.absolute.path;
  }
}
