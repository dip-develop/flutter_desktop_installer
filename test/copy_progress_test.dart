import 'dart:io';

import 'package:flutter_desktop_installer/src/installer/copy.dart';
import 'package:test/test.dart';

Directory _tempDir() {
  final dir = Directory.systemTemp.createTempSync('copy_progress_');
  addTearDown(() => dir.deleteSync(recursive: true));
  return dir;
}

void main() {
  test('throttles to at most one line per interval', () {
    final sink = StringBuffer();
    final progress = CopyProgress(
      sink,
      interval: const Duration(milliseconds: 50),
    );
    final tmp = _tempDir();
    final file = File('${tmp.path}/f.txt')..writeAsStringSync('data');
    // Tick 10 times fast (well under the 50ms interval between ticks).
    for (var i = 0; i < 10; i++) {
      progress.tick(file);
    }
    progress.done();
    // At most one intermediate line from the ticks plus the final done() line.
    expect(
        sink.toString().split('\n').where((l) => l.isNotEmpty), hasLength(2));
  });

  test('formats bytes as MB with one decimal', () {
    final sink = StringBuffer();
    final progress = CopyProgress(sink);
    final tmp = _tempDir();
    // 1.5 MB = 1572864 bytes.
    final file = File('${tmp.path}/big.bin')
      ..writeAsBytesSync(List.filled(1572864, 0));
    progress.tick(file);
    progress.done();
    expect(sink.toString(), contains('  copying… 1 files / 1.5 MB'));
  });

  test('done with zero files emits nothing', () {
    final sink = StringBuffer();
    final progress = CopyProgress(sink);
    progress.done();
    expect(sink.toString(), isEmpty);
  });
}
