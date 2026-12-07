import 'dart:async';
import 'dart:io';

import 'package:args/args.dart';
import 'package:args/command_runner.dart';

import '../builder/builder.dart';
import '../discovery/project.dart';
import '../host/platform.dart';
import '../installer/installer.dart';
import '../prerequisites/doctor.dart';
import '../version.dart';

/// The CLI runner for flutter_install_app.
///
/// Subcommands are wired for Linux; other platforms print "Linux-only for now"
/// and return 69. Output goes through the injected [stdout]/[stderr] sinks
/// (defaults to the real stdout/stderr) so tests can capture output.
/// [processRunner] and [installerFactory] are injectable for testing.
///
/// Exit codes: 0 success; 64 usage/discovery error; 69 unsupported platform;
/// 70 unexpected/build/install failure.
class CliRunner extends CommandRunner<int> {
  CliRunner({
    StringSink? stdout,
    StringSink? stderr,
    ProcessRunner? processRunner,
    LinuxInstaller Function(String appName)? installerFactory,
  })  : _stdout = stdout ?? defaultStdout(),
        _stderr = stderr ?? defaultStderr(),
        _processRunner = processRunner ?? defaultRunner,
        _installerFactory =
            installerFactory ?? ((appName) => LinuxInstaller(appName: appName)),
        super(
          'flutter_install_app',
          'Build and install a Flutter desktop app locally.',
        ) {
    argParser.addFlag(
      'version',
      abbr: 'v',
      negatable: false,
      help: 'Show the version and exit.',
    );

    addCommand(_DoctorCommand(_stdout, _stderr, _processRunner));
    addCommand(_InfoCommand(_stdout, _stderr));
    addCommand(_InstallCommand(
      _stdout,
      _stderr,
      _processRunner,
      _installerFactory,
      update: false,
    ));
    addCommand(_InstallCommand(
      _stdout,
      _stderr,
      _processRunner,
      _installerFactory,
      update: true,
    ));
    addCommand(_UninstallCommand(_stdout, _stderr, _installerFactory));
  }

  final StringSink _stdout;
  final StringSink _stderr;
  final ProcessRunner _processRunner;
  final LinuxInstaller Function(String appName) _installerFactory;

  static StringSink defaultStdout() => stdout;
  static StringSink defaultStderr() => stderr;

  /// The stdout sink used for output.
  StringSink get out => _stdout;

  /// The stderr sink used for errors and usage messages.
  StringSink get err => _stderr;

  @override
  void printUsage() {
    _stdout.write(usage);
  }

  @override
  Future<int> run(Iterable<String> args) async {
    try {
      return await super.run(args) ?? 64;
    } on UsageException catch (error) {
      _stderr.writeln('Error: ${error.message}');
      printUsage();
      return 64;
    }
  }

  @override
  Future<int?> runCommand(ArgResults topLevelResults) async {
    if (topLevelResults.flag('help')) {
      printUsage();
      return 0;
    }
    if (topLevelResults.flag('version')) {
      _stdout.writeln('flutter_install_app $packageVersion');
      return 0;
    }
    return await super.runCommand(topLevelResults);
  }
}

/// Base class for Linux-only subcommands.
abstract class _LinuxCommand extends Command<int> {
  _LinuxCommand(this._name, this._description, this._stdout, this._stderr);

  final String _name;
  final String _description;
  final StringSink _stdout;
  final StringSink _stderr;

  @override
  String get name => _name;

  @override
  String get description => _description;

  /// Returns 69-coded result when not on Linux; null otherwise.
  ///
  /// An unrecognized host OS (PlatformKind.current() throws) is also treated
  /// as unsupported: prints "unsupported platform" and returns 69.
  int? _requireLinux() {
    try {
      if (PlatformKind.current() != PlatformKind.linux) {
        _stderr.writeln('Linux-only for now');
        return 69;
      }
    } catch (_) {
      _stderr.writeln('unsupported platform');
      return 69;
    }
    return null;
  }
}

class _DoctorCommand extends _LinuxCommand {
  _DoctorCommand(StringSink stdout, StringSink stderr, this._runner)
      : super('doctor', 'Check prerequisites.', stdout, stderr);

  final ProcessRunner _runner;

  @override
  FutureOr<int> run() async {
    final gate = _requireLinux();
    if (gate != null) return gate;
    final report = await Doctor(runner: _runner).run();
    for (final check in report.checks) {
      _stdout.writeln(
          '${check.name}: ${check.ok ? 'ok' : 'FAIL'} - ${check.detail}');
    }
    return report.exitCode;
  }
}

class _InfoCommand extends _LinuxCommand {
  _InfoCommand(StringSink stdout, StringSink stderr)
      : super('info', 'Show project info.', stdout, stderr);

  @override
  FutureOr<int> run() async {
    final gate = _requireLinux();
    if (gate != null) return gate;
    final project = FlutterProject.find();
    if (project == null) {
      _stderr.writeln(
          'Error: no Flutter project found (pubspec.yaml with a flutter: section)');
      return 64;
    }
    final cfg = project.config;
    _stdout.writeln('App name: ${project.appName}');
    _stdout.writeln('Path: ${project.path.path}');
    _stdout.writeln('Platform: ${PlatformKind.current().name}');
    _stdout.writeln('Config: appName=${cfg.appName ?? '(default)'}, '
        'icon=${cfg.icon ?? '(none)'}, dest=${cfg.dest ?? '(none)'}, '
        'installFolderName=${cfg.installFolderName ?? '(none)'}, '
        'installPath=${cfg.installPath ?? '(none)'}');
    return 0;
  }
}

class _InstallCommand extends _LinuxCommand {
  _InstallCommand(
    StringSink stdout,
    StringSink stderr,
    this._runner,
    this._installerFactory, {
    required this.update,
  }) : super(
            update ? 'update' : 'install',
            update ? 'Update the installed app.' : 'Install the app locally.',
            stdout,
            stderr);

  final bool update;
  final ProcessRunner _runner;
  final LinuxInstaller Function(String appName) _installerFactory;

  @override
  FutureOr<int> run() async {
    final gate = _requireLinux();
    if (gate != null) return gate;
    final project = FlutterProject.find();
    if (project == null) {
      _stderr.writeln(
          'Error: no Flutter project found (pubspec.yaml with a flutter: section)');
      return 64;
    }
    final result =
        await AppBuilder(runner: _runner).build(project, PlatformKind.linux);
    if (!result.success) {
      _stderr.writeln('Error: flutter build failed');
      if (result.stderr.isNotEmpty) _stderr.writeln(result.stderr);
      return 70;
    }
    final config = project.config;
    // Shared resolution so install/uninstall agree:
    // installPath > dest > installFolderName > default for dest; the
    // launcher dir comes from the installer (XDG default, injectable).
    final destDir = config.resolveDest(appName: project.appName);
    final installer = _installerFactory(project.appName);
    final launcherDir = installer.defaultLauncherDir.path;
    final launcherName = '${project.appName}.desktop';

    try {
      final installResult = await installer.install(InstallInput(
        bundlePath: result.bundlePath,
        appName: project.appName,
        binaryName: project.binaryName,
        icon: config.icon,
        destDir: destDir,
        launcherDir: launcherDir,
        launcherName: launcherName,
      ));
      _stdout.writeln(installResult.wasUpdated
          ? 'Updated ${project.appName} to ${installResult.destDir}'
          : 'Installed ${project.appName} to ${installResult.destDir}');
      _stdout.writeln('Launcher: ${installResult.launcherPath}');
      return 0;
    } catch (error) {
      _stderr.writeln('Error: install failed: $error');
      return 70;
    }
  }
}

class _UninstallCommand extends _LinuxCommand {
  _UninstallCommand(
    StringSink stdout,
    StringSink stderr,
    this._installerFactory,
  ) : super('uninstall', 'Uninstall the app.', stdout, stderr);

  final LinuxInstaller Function(String appName) _installerFactory;

  @override
  FutureOr<int> run() async {
    final gate = _requireLinux();
    if (gate != null) return gate;
    final project = FlutterProject.find();
    if (project == null) {
      _stderr.writeln(
          'Error: no Flutter project found (pubspec.yaml with a flutter: section)');
      return 64;
    }
    final config = project.config;
    // Same shared resolution as install, so uninstall finds what install wrote.
    final destDir = config.resolveDest(appName: project.appName);
    final installer = _installerFactory(project.appName);
    final launcherDir = installer.defaultLauncherDir.path;
    final launcherName = '${project.appName}.desktop';
    try {
      await installer.uninstall(
        destDir: destDir,
        launcherDir: launcherDir,
        launcherName: launcherName,
      );
      _stdout.writeln('Uninstalled ${project.appName}');
      return 0;
    } catch (error) {
      _stderr.writeln('Error: uninstall failed: $error');
      return 70;
    }
  }
}
