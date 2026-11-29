/// Inputs for installing a bundle locally.
class InstallInput {
  // TODO: bundle path, app name, icon, destination, etc.
}

/// Result of a local install operation.
class InstallResult {
  // TODO: destination path, launcher path, etc.
}

/// Abstract contract for a desktop installer backend.
abstract class DesktopInstaller {
  /// Returns whether the app is already installed locally.
  Future<bool> isInstalled();

  /// Installs the bundle into the local location.
  Future<InstallResult> install(InstallInput input);

  /// Removes the local install.
  Future<void> uninstall();
}

/// Linux (Debian/Fedora) installer backend.
class LinuxInstaller implements DesktopInstaller {
  @override
  Future<bool> isInstalled() async =>
      throw UnimplementedError('not implemented yet');

  @override
  Future<InstallResult> install(InstallInput input) async =>
      throw UnimplementedError('not implemented yet');

  @override
  Future<void> uninstall() async =>
      throw UnimplementedError('not implemented yet');
}

/// macOS installer backend.
class MacOSInstaller implements DesktopInstaller {
  @override
  Future<bool> isInstalled() async =>
      throw UnimplementedError('not implemented yet');

  @override
  Future<InstallResult> install(InstallInput input) async =>
      throw UnimplementedError('not implemented yet');

  @override
  Future<void> uninstall() async =>
      throw UnimplementedError('not implemented yet');
}

/// Windows installer backend.
class WindowsInstaller implements DesktopInstaller {
  @override
  Future<bool> isInstalled() async =>
      throw UnimplementedError('not implemented yet');

  @override
  Future<InstallResult> install(InstallInput input) async =>
      throw UnimplementedError('not implemented yet');

  @override
  Future<void> uninstall() async =>
      throw UnimplementedError('not implemented yet');
}
