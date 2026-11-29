import 'dart:async';
import 'dart:io';

import 'package:args/args.dart';
import 'package:args/command_runner.dart';

import '../version.dart';

/// The CLI runner for flutter_install_app.
///
/// Subcommands are stubs; real implementations are wired up later. Output
/// goes through the injected [stdout]/[stderr] sinks (defaults to the real
/// stdout/stderr) so tests can capture output.
class CliRunner extends CommandRunner<int> {
  CliRunner({StringSink? stdout, StringSink? stderr})
      : _stdout = stdout ?? defaultStdout(),
        _stderr = stderr ?? defaultStderr(),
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

    // TODO: wire up real subcommand implementations.
    addCommand(
        _StubCommand('install', 'Install the app locally (stub).', _stdout));
    addCommand(
        _StubCommand('update', 'Update the installed app (stub).', _stdout));
    addCommand(_StubCommand('uninstall', 'Uninstall the app (stub).', _stdout));
    addCommand(_StubCommand('doctor', 'Check prerequisites (stub).', _stdout));
    addCommand(_StubCommand('info', 'Show project info (stub).', _stdout));
  }

  final StringSink _stdout;
  final StringSink _stderr;

  static StringSink defaultStdout() => stdout;
  static StringSink defaultStderr() => stderr;

  /// The stdout sink used for output.
  StringSink get out => _stdout;

  /// The stderr sink used for errors and usage messages.
  StringSink get err => _stderr;

  @override
  void printUsage() {
    // Write usage to the injected stdout sink instead of the real stdout.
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
    // No command selected: print usage; null maps to exit 64 in run().
    return await super.runCommand(topLevelResults);
  }
}

class _StubCommand extends Command<int> {
  _StubCommand(this._name, this._description, this._sink);

  final String _name;
  final String _description;
  final StringSink _sink;

  @override
  String get name => _name;

  @override
  String get description => _description;

  @override
  FutureOr<int> run() async {
    _sink.writeln('$name: not implemented yet');
    return 69;
  }
}
