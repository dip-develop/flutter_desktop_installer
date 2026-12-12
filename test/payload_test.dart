import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_desktop_installer/src/pack/payload.dart';
import 'package:test/test.dart';

void main() {
  late Directory tempDir;
  late String outputPath;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('payload_test');
    outputPath = '${tempDir.path}${Platform.pathSeparator}app.bin';
    addTearDown(() => tempDir.delete(recursive: true));
  });

  test('magic is 16 ASCII bytes', () {
    expect(magic, 'FDI-INSTALLER-v1');
    expect(ascii.encode(magic).length, 16);
  });

  test('round-trips a non-empty payload', () async {
    final payload = Uint8List.fromList(
      List.generate(300, (i) => i % 251),
    );

    await appendPayload(outputPath: outputPath, payloadBytes: payload);

    final length = await readTrailer(outputPath);
    expect(length, payload.length);

    final sliced = await slicePayload(outputPath, length!);
    expect(sliced, payload);
  });

  test('appends to an existing file', () async {
    await File(outputPath).writeAsBytes([1, 2, 3]);
    final payload = Uint8List.fromList([9, 8, 7]);

    await appendPayload(outputPath: outputPath, payloadBytes: payload);

    final length = await readTrailer(outputPath);
    expect(length, payload.length);
    final sliced = await slicePayload(outputPath, length!);
    expect(sliced, payload);
  });

  test('empty payload round-trips', () async {
    await appendPayload(outputPath: outputPath, payloadBytes: []);

    final length = await readTrailer(outputPath);
    expect(length, 0);
    final sliced = await slicePayload(outputPath, 0);
    expect(sliced, isEmpty);
  });

  test('returns null when the trailer magic is absent', () async {
    await File(outputPath).writeAsBytes([1, 2, 3, 4, 5]);
    expect(await readTrailer(outputPath), isNull);
  });

  test('returns null for an empty file', () async {
    await File(outputPath).writeAsBytes([]);
    expect(await readTrailer(outputPath), isNull);
  });

  test('parses the zero-padded decimal length', () async {
    final payload = Uint8List.fromList(List.filled(1024, 0x61));
    await appendPayload(outputPath: outputPath, payloadBytes: payload);
    final length = await readTrailer(outputPath);
    expect(length, 1024);
  });
}
