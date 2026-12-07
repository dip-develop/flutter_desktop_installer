import 'package:logging/logging.dart' as logging;

/// A thin wrapper over [package:logging] for flutter_desktop_installer.
///
/// Logs messages via a [logging.Logger] and optionally also writes them to a
/// [StringSink] sink — useful for tests and capturing output.
class AppLogger {
  /// Creates an [AppLogger].
  ///
  /// [level] sets the minimum level emitted (defaults to [logging.Level.INFO])
  /// by filtering records manually. [sink], when provided, receives each
  /// logged message via [StringSink.writeln]; when omitted, messages are
  /// dropped after being logged (quiet by default, suitable for library use —
  /// CLI output is written to its own sinks, not through this logger).
  AppLogger({logging.Level level = logging.Level.INFO, StringSink? sink})
      : _logger = logging.Logger('flutter_desktop_installer'),
        _sink = sink,
        _minLevel = level;

  final logging.Logger _logger;
  final logging.Level _minLevel;
  final StringSink? _sink;

  /// Logs [message] at info level.
  void info(String message) => _log(logging.Level.INFO, message);

  /// Logs [message] at warning level.
  void warning(String message) => _log(logging.Level.WARNING, message);

  /// Logs [message] at error level.
  void error(String message) => _log(logging.Level.SEVERE, message);

  /// Logs [message] at finer (fine) level.
  void fine(String message) => _log(logging.Level.FINE, message);

  /// Logs [message] at debug level.
  void debug(String message) => _log(logging.Level.FINEST, message);

  void _log(logging.Level level, String message) {
    if (level.value < _minLevel.value) return;
    _logger.log(level, message);
    _sink?.writeln(message);
  }
}
