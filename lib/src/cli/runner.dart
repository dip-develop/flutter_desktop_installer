import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:args/command_runner.dart';
import 'package:path/path.dart' as p;

import '../builder/builder.dart';
import '../discovery/project.dart';
import '../host/platform.dart';
import '../installer/copy.dart';
import '../installer/installer.dart';
import '../pack/archive.dart';
import '../pack/export.dart';
import '../pack/from_manifest.dart';
import '../pack/manifest.dart';
import '../pack/payload.dart';
import '../prerequisites/doctor.dart';
import '../reporting/logger.dart';
import '../version.dart';
import 'progress.dart';

/// The CLI runner for flutter_desktop_installer.
///
/// Subcommands are wired for Linux, macOS and Windows; other platforms
/// print an "unsupported platform" message and return 69. Output
/// goes through the injected [stdout]/[stderr] sinks (defaults to the real
/// stdout/stderr) so tests can capture output. [processRunner],
/// [installerFactory] and [hostPlatform] are injectable for testing;
/// [hostPlatform] defaults to the detected host platform, so production
/// behavior is unchanged.
///
/// Exit codes: 0 success; 64 usage/discovery error; 69 unsupported platform;
/// 70 unexpected/build/install failure.
class CliRunner extends CommandRunner<int> {
  CliRunner({
    StringSink? stdout,
    StringSink? stderr,
    ProcessRunner? processRunner,
    DesktopInstaller Function(String appName)? installerFactory,
    PlatformKind? hostPlatform,
    String? resolvedExecutablePath,
    Duration firstTick = const Duration(seconds: 5),
    Duration heartbeatInterval = const Duration(seconds: 10),
  })  : _stdout = stdout ?? defaultStdout(),
        _stderr = stderr ?? defaultStderr(),
        _processRunner = processRunner ?? defaultRunner,
        _hostPlatform = hostPlatform,
        _resolvedExecutablePath =
            resolvedExecutablePath ?? _defaultResolvedExecutable(),
        _firstTick = firstTick,
        _heartbeatInterval = heartbeatInterval,
        super(
          'flutter_desktop_installer',
          'Build and install a Flutter desktop app locally.',
        ) {
    _installerFactory =
        installerFactory ?? _defaultInstallerFactory(hostPlatform, _stderr);
    argParser.addFlag(
      'version',
      abbr: 'v',
      negatable: false,
      help: 'Show the version and exit.',
    );

    addCommand(_DoctorCommand(_stdout, _stderr, _processRunner, _hostPlatform));
    addCommand(_InfoCommand(_stdout, _stderr, _hostPlatform));
    addCommand(_InstallCommand(
      _stdout,
      _stderr,
      _processRunner,
      _installerFactory,
      _hostPlatform,
      update: false,
      firstTick: _firstTick,
      heartbeatInterval: _heartbeatInterval,
    ));
    addCommand(_InstallCommand(
      _stdout,
      _stderr,
      _processRunner,
      _installerFactory,
      _hostPlatform,
      update: true,
      firstTick: _firstTick,
      heartbeatInterval: _heartbeatInterval,
    ));
    addCommand(
        _UninstallCommand(_stdout, _stderr, _installerFactory, _hostPlatform));
    addCommand(_ExportCommand(_stdout, _stderr, _processRunner, _hostPlatform));
  }

  final StringSink _stdout;
  final StringSink _stderr;
  final ProcessRunner _processRunner;
  late final DesktopInstaller Function(String appName) _installerFactory;

  /// Path to the executable whose trailer drives the self-extracting run. Null
  /// means resolve [Platform.resolvedExecutable] (symbolic links followed).
  final String _resolvedExecutablePath;

  static String _defaultResolvedExecutable() {
    final file = File(Platform.resolvedExecutable);
    try {
      return file.resolveSymbolicLinksSync();
    } catch (_) {
      return file.absolute.path;
    }
  }

  /// Default installer factory for [hostPlatform]: builds the backend for
  /// the injected platform, or detects it at call time (null) — after the
  /// platform gate passed, so an unsupported host never gets here in
  /// practice. Backends get an [AppLogger] wired to [stderr] so their
  /// warnings and info reach the CLI's error stream.
  static DesktopInstaller Function(String appName) _defaultInstallerFactory(
      PlatformKind? hostPlatform, StringSink stderr) {
    return (appName) {
      final kind = hostPlatform ?? PlatformKind.current();
      return _installerFor(kind, appName, AppLogger(sink: stderr));
    };
  }

  /// Builds the installer backend for [kind], logging via [logger].
  static DesktopInstaller _installerFor(
      PlatformKind kind, String appName, AppLogger logger) {
    switch (kind) {
      case PlatformKind.linux:
        return LinuxInstaller(appName: appName, logger: logger);
      case PlatformKind.macos:
        return MacOSInstaller(appName: appName, logger: logger);
      case PlatformKind.windows:
        return WindowsInstaller(appName: appName, logger: logger);
    }
  }

  /// Injected host platform override; null means detect via
  /// [PlatformKind.current] at command time.
  final PlatformKind? _hostPlatform;

  /// Build heartbeat cadence injected into the install/update commands.
  final Duration _firstTick;
  final Duration _heartbeatInterval;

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
    if (args.isEmpty) {
      final fromPayload = await _tryRunFromPayload();
      if (fromPayload != null) return fromPayload;
    }
    try {
      return await super.run(args) ?? 64;
    } on UsageException catch (error) {
      _stderr.writeln('Error: ${error.message}');
      printUsage();
      return 64;
    }
  }

  /// Runs as a self-extracting installer when [_resolvedExecutablePath] carries
  /// a payload trailer and no subcommand/flag was given. Returns the exit code
  /// when a payload was present, else null to fall through to normal dispatch.
  Future<int?> _tryRunFromPayload() async {
    final trailerLength = await readTrailer(_resolvedExecutablePath);
    if (trailerLength == null) return null;
    final slice = await slicePayload(_resolvedExecutablePath, trailerLength);
    final into = Directory.systemTemp.createTempSync('installer_payload_');
    try {
      final (bundleDir, manifestJson, iconPath) =
          await extractPayload(archiveBytes: slice, into: into);
      final manifest = InstallManifest.fromJson(
          jsonDecode(manifestJson) as Map<String, Object?>);
      if (manifest.platform != PlatformKind.current().name) {
        _stderr.writeln('unsupported platform');
        return 69;
      }
      return await runInstallerFromManifest(
        manifest: manifest,
        bundlePath: bundleDir,
        iconPath: iconPath,
        installerFactory: _installerFactory,
        stdout: _stdout,
        stderr: _stderr,
      );
    } finally {
      into.deleteSync(recursive: true);
    }
  }

  @override
  Future<int?> runCommand(ArgResults topLevelResults) async {
    if (topLevelResults.flag('help')) {
      printUsage();
      return 0;
    }
    if (topLevelResults.flag('version')) {
      _stdout.writeln('flutter_desktop_installer $packageVersion');
      return 0;
    }
    return await super.runCommand(topLevelResults);
  }
}

/// Base class for subcommands gated on the host platform.
abstract class _SupportedCommand extends Command<int> {
  _SupportedCommand(this._name, this._description, this._stdout, this._stderr,
      this._hostPlatform);

  final String _name;
  final String _description;
  final StringSink _stdout;
  final StringSink _stderr;
  final PlatformKind? _hostPlatform;

  @override
  String get name => _name;

  @override
  String get description => _description;

  /// Returns the host platform when it is supported (Linux, macOS or
  /// Windows); otherwise prints "unsupported platform" to stderr and
  /// returns null — the caller should return 69.
  ///
  /// An unrecognized host OS (PlatformKind.current() throws) is also treated
  /// as unsupported: prints "unsupported platform".
  ///
  /// Reachability of the 69 branch: only via [PlatformKind.current] throwing
  /// [UnsupportedError] on an unrecognized host OS — not injectable through
  /// [CliRunner.hostPlatform], so no test drives exit 69 end-to-end.
  PlatformKind? _requireSupported() {
    try {
      final kind = _hostPlatform ?? PlatformKind.current();
      switch (kind) {
        case PlatformKind.linux:
        case PlatformKind.macos:
        case PlatformKind.windows:
          return kind;
      }
    } catch (_) {
      _stderr.writeln('unsupported platform');
    }
    return null;
  }
}

class _DoctorCommand extends _SupportedCommand {
  _DoctorCommand(StringSink stdout, StringSink stderr, this._runner,
      PlatformKind? hostPlatform)
      : super('doctor', 'Check prerequisites.', stdout, stderr, hostPlatform);

  final ProcessRunner _runner;

  @override
  FutureOr<int> run() async {
    final platform = _requireSupported();
    if (platform == null) return 69;
    final report = await Doctor(runner: _runner).run(platform: platform);
    for (final check in report.checks) {
      _stdout.writeln(
          '${check.name}: ${check.ok ? 'ok' : 'FAIL'} - ${check.detail}');
    }
    return report.exitCode;
  }
}

class _InfoCommand extends _SupportedCommand {
  _InfoCommand(StringSink stdout, StringSink stderr, PlatformKind? hostPlatform)
      : super('info', 'Show project info.', stdout, stderr, hostPlatform);

  @override
  FutureOr<int> run() async {
    final platform = _requireSupported();
    if (platform == null) return 69;
    final project = FlutterProject.find();
    if (project == null) {
      _stderr.writeln(
          'Error: no Flutter project found (pubspec.yaml with a flutter: section)');
      return 64;
    }
    final cfg = project.config;
    _stdout.writeln('App name: ${project.appName}');
    _stdout.writeln('Path: ${project.path.path}');
    _stdout.writeln('Platform: ${platform.name}');
    _stdout.writeln('Config: appName=${cfg.appName ?? '(default)'}, '
        'icon=${cfg.icon ?? '(none)'}, dest=${cfg.dest ?? '(none)'}, '
        'installFolderName=${cfg.installFolderName ?? '(none)'}, '
        'installPath=${cfg.installPath ?? '(none)'}');
    return 0;
  }
}

class _ExportCommand extends _SupportedCommand {
  _ExportCommand(StringSink stdout, StringSink stderr, this._runner,
      PlatformKind? hostPlatform)
      : super('export', 'Build a self-extracting installer.', stdout, stderr,
            hostPlatform) {
    argParser.addOption(
      'output',
      abbr: 'o',
      help:
          'Output file path (default: <project>/dist/<appName>-<platform>-installer).',
    );
    argParser.addFlag(
      'release',
      help: 'Build in release mode (default).',
    );
    argParser.addFlag(
      'debug',
      help: 'Build in debug mode.',
    );
    argParser.addFlag(
      'profile',
      help: 'Build in profile mode.',
    );
  }

  final ProcessRunner _runner;

  @override
  FutureOr<int> run() async {
    final platform = _requireSupported();
    if (platform == null) return 69;
    final project = FlutterProject.find();
    if (project == null) {
      _stderr.writeln(
          'Error: no Flutter project found (pubspec.yaml with a flutter: section)');
      return 64;
    }
    final args = argResults;
    final mode = switch (args) {
      null => BuildMode.release,
      _ when (args['debug'] as bool) => BuildMode.debug,
      _ when (args['profile'] as bool) => BuildMode.profile,
      _ => BuildMode.release,
    };
    return exportInstaller(
      project: project,
      platform: platform,
      buildMode: mode,
      outputPath: args?['output'] as String?,
      processRunner: _runner,
      stdout: _stdout,
      stderr: _stderr,
    );
  }
}

class _InstallCommand extends _SupportedCommand {
  _InstallCommand(
    StringSink stdout,
    StringSink stderr,
    this._runner,
    this._installerFactory,
    PlatformKind? hostPlatform, {
    required this.update,
    this.firstTick = const Duration(seconds: 5),
    this.heartbeatInterval = const Duration(seconds: 10),
  })  : _logger = AppLogger(sink: stderr),
        super(
            update ? 'update' : 'install',
            update ? 'Update the installed app.' : 'Install the app locally.',
            stdout,
            stderr,
            hostPlatform);

  final bool update;
  final ProcessRunner _runner;
  final DesktopInstaller Function(String appName) _installerFactory;
  final AppLogger _logger;

  /// Delay before the first build-progress heartbeat line.
  final Duration firstTick;

  /// Steady cadence of build-progress heartbeat lines after the first.
  final Duration heartbeatInterval;

  @override
  FutureOr<int> run() async {
    final platform = _requireSupported();
    if (platform == null) return 69;
    final project = FlutterProject.find();
    if (project == null) {
      _stderr.writeln(
          'Error: no Flutter project found (pubspec.yaml with a flutter: section)');
      return 64;
    }
    _stdout.writeln(
        'Building ${project.appName} (flutter build ${platform.buildTarget})…');
    final result = await withHeartbeat(
      () => AppBuilder(runner: _runner).build(project, platform),
      _stdout,
      project.appName,
      firstDelay: firstTick,
      interval: heartbeatInterval,
    );
    if (!result.success) {
      _stderr.writeln('Error: flutter build failed');
      if (result.stderr.isNotEmpty) _stderr.writeln(result.stderr);
      return 70;
    }
    final config = project.config;
    // Resolve the icon against the project root so a relative pubspec path
    // (e.g. `assets/icon.png`) works regardless of the caller's CWD.
    // Absolute paths pass through unchanged. Resolved here so installers and
    // the later state file all see the same absolute path.
    final resolvedIcon = _resolveIcon(config.icon, project.path.path);
    if (resolvedIcon != null) {
      _logger.info('Resolved icon: $resolvedIcon');
    }
    // Shared resolution so install/uninstall agree:
    // installPath > dest > installFolderName > platform default; the
    // launcher dir comes from the installer when it has one (Linux XDG
    // default, injectable); macOS/Windows write their own launchers
    // (Start Menu shortcut on Windows) — launcherDir stays null there.
    final destDir =
        config.resolveDest(appName: project.appName, platform: platform);
    final installer = _installerFactory(project.appName);
    final linuxInstaller = installer is LinuxInstaller ? installer : null;
    final launcherDir = linuxInstaller?.defaultLauncherDir.path;
    final launcherName =
        linuxInstaller != null ? '${project.appName}.desktop' : null;

    if (update &&
        !await installer.isInstalled(
          destDir: destDir,
          launcherDir: launcherDir,
          launcherName: launcherName,
        )) {
      _logger.warning('nothing to update, installing fresh');
    }

    _stdout.writeln('Copying bundle to $destDir…');
    try {
      final installResult = await installer.install(InstallInput(
        bundlePath: result.bundlePath,
        appName: project.appName,
        binaryName: project.binaryName,
        icon: resolvedIcon,
        destDir: destDir,
        launcherDir: launcherDir,
        launcherName: launcherName,
        progress: CopyProgress(_stdout),
      ));
      _stdout.writeln(installResult.wasUpdated
          ? 'Updated ${project.appName} to ${installResult.destDir}'
          : 'Installed ${project.appName} to ${installResult.destDir}');
      final launcherPath = installResult.launcherPath;
      if (launcherPath != null) {
        _stdout.writeln('Launcher: $launcherPath');
      }
      return 0;
    } catch (error) {
      _stderr.writeln('Error: install failed: $error');
      return 70;
    }
  }

  /// Resolves [icon] against [projectPath]: absolute paths pass through
  /// unchanged, relative paths are joined to the project root.
  static String? _resolveIcon(String? icon, String projectPath) {
    if (icon == null) return null;
    return p.isAbsolute(icon) ? icon : p.join(projectPath, icon);
  }
}

class _UninstallCommand extends _SupportedCommand {
  _UninstallCommand(
    StringSink stdout,
    StringSink stderr,
    this._installerFactory,
    PlatformKind? hostPlatform,
  ) : super('uninstall', 'Uninstall the app.', stdout, stderr, hostPlatform);

  final DesktopInstaller Function(String appName) _installerFactory;

  @override
  FutureOr<int> run() async {
    final platform = _requireSupported();
    if (platform == null) return 69;
    final project = FlutterProject.find();
    if (project == null) {
      _stderr.writeln(
          'Error: no Flutter project found (pubspec.yaml with a flutter: section)');
      return 64;
    }
    final config = project.config;
    // Same shared resolution as install, so uninstall finds what install wrote.
    final destDir =
        config.resolveDest(appName: project.appName, platform: platform);
    final installer = _installerFactory(project.appName);
    try {
      await installer.uninstall(destDir: destDir);
      _stdout.writeln('Uninstalled ${project.appName}');
      return 0;
    } catch (error) {
      _stderr.writeln('Error: uninstall failed: $error');
      return 70;
    }
  }
}
