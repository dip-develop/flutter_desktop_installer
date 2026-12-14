import '../host/platform.dart';
import '../installer/copy.dart';
import '../installer/installer.dart';
import '../registry/app_registry.dart';
import 'manifest.dart';

/// Runs an install from a rehydrated payload manifest.
///
/// Mirrors the tail of `_InstallCommand.run`: resolves the destination via the
/// manifest's config, constructs the backend installer for [manifest.appName],
/// computes the Linux launcher dir/name (other platforms ignore them), and
/// installs [bundlePath] into that destination.
///
/// Returns 0 on success and 70 when the install fails. [iconPath] is the
/// extracted payload icon, or null when the payload packaged none.
Future<int> runInstallerFromManifest({
  required InstallManifest manifest,
  required String bundlePath,
  String? iconPath,
  required DesktopInstaller Function(String appName) installerFactory,
  AppRegistry? registry,
  required StringSink stdout,
  required StringSink stderr,
}) async {
  final platform = PlatformKind.forOperatingSystem(manifest.platform);
  final destDir = manifest.toConfig().resolveDest(
        appName: manifest.appName,
        platform: platform,
      );
  final installer = installerFactory(manifest.appName);
  final linuxInstaller = installer is LinuxInstaller ? installer : null;
  final launcherDir = linuxInstaller?.defaultLauncherDir.path;
  final launcherName =
      linuxInstaller != null ? '${manifest.appName}.desktop' : null;
  try {
    final result = await installer.install(InstallInput(
      bundlePath: bundlePath,
      appName: manifest.appName,
      binaryName: manifest.binaryName,
      icon: iconPath,
      destDir: destDir,
      launcherDir: launcherDir,
      launcherName: launcherName,
      progress: CopyProgress(stdout),
    ));
    stdout.writeln(result.wasUpdated
        ? 'Updated ${manifest.appName} to ${result.destDir}'
        : 'Installed ${manifest.appName} to ${result.destDir}');
    final launcherPath = result.launcherPath;
    if (launcherPath != null) {
      stdout.writeln('Launcher: $launcherPath');
    }
    if (registry != null) {
      try {
        await registry.upsert(InstalledApp(
          appName: manifest.appName,
          destDir: result.destDir,
          installedAt: DateTime.now().toIso8601String(),
        ));
      } catch (e) {
        stderr.writeln('Warning: could not record install in registry: $e');
      }
    }
    return 0;
  } catch (error) {
    stderr.writeln('Error: install failed: $error');
    return 70;
  }
}
