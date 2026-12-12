import 'dart:io';
import 'dart:typed_data';

/// 16 ASCII bytes identifying the payload framing.
const String magic = 'FDI-INSTALLER-v1';

final List<int> _magicBytes = magic.codeUnits;

/// Trailer size: 8-byte zero-padded decimal payload length + magic.
const int trailerLength = 8 + 16;

String _encodeLength(int length) => length.toString().padLeft(8, '0');

/// Writes [payloadBytes] followed by a 24-byte trailer to the file at
/// [outputPath], overwriting it if it already exists.
Future<void> appendPayload({
  required String outputPath,
  required List<int> payloadBytes,
}) async {
  final file = File(outputPath);
  final sink = file.openWrite();
  sink.add(payloadBytes);
  sink.add(_encodeLength(payloadBytes.length).codeUnits);
  sink.add(magic.codeUnits);
  await sink.close();
}

/// Reads the trailing 24 bytes of [filePath].
///
/// Returns the 8-byte zero-padded decimal payload length when the trailing 16
/// bytes equal [magic], otherwise null. Seeks to the tail rather than reading
/// the whole file, since the payload can be large.
Future<int?> readTrailer(String filePath) async {
  final file = File(filePath);
  final length = await file.length();
  if (length < trailerLength) {
    return null;
  }
  final raf = await file.open();
  try {
    await raf.setPosition(length - trailerLength);
    final tail = await raf.read(trailerLength);
    if (!_hasMagic(tail)) {
      return null;
    }
    final lengthText = String.fromCharCodes(tail.sublist(0, 8));
    return int.tryParse(lengthText);
  } finally {
    await raf.close();
  }
}

bool _hasMagic(List<int> tail) {
  for (var i = 0; i < _magicBytes.length; i++) {
    if (tail[8 + i] != _magicBytes[i]) {
      return false;
    }
  }
  return true;
}

/// Reads the first [length] bytes (the payload slice) of [filePath].
Future<Uint8List> slicePayload(String filePath, int length) async {
  final raf = await File(filePath).open();
  try {
    return await raf.read(length);
  } finally {
    await raf.close();
  }
}
