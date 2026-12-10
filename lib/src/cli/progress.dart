import 'dart:async';

/// Runs [work] while emitting a periodic heartbeat line to [sink] on how long
/// the operation has been running. The first line is printed after
/// [firstDelay], then one every [interval], until [work] completes — the
/// timer is cancelled even when [work] throws. Uses whole elapsed seconds so
/// the output is stable and easy to assert.
Future<T> withHeartbeat<T>(
  Future<T> Function() work,
  StringSink sink,
  String label, {
  Duration firstDelay = const Duration(seconds: 5),
  Duration interval = const Duration(seconds: 10),
}) async {
  final stopwatch = Stopwatch()..start();
  Timer? timer;
  void emit() {
    sink.writeln('  still building $label (${stopwatch.elapsed.inSeconds}s)');
  }

  timer = Timer.periodic(firstDelay, (t) {
    emit();
    // Re-arm onto the steady cadence after the first tick.
    t.cancel();
    timer = Timer.periodic(interval, (_) => emit());
  });
  try {
    return await work();
  } finally {
    timer?.cancel();
  }
}
