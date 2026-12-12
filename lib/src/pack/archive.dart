import 'dart:io';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

/// Gzip-compressed tar payload: `manifest.json` at root, the bundle tree under
/// `bundle/` (relative paths preserved), and optionally the icon under
/// `icon/<basename>`. Symlinks are stored as symbolic-link tar entries and are
/// not flattened to their target bytes (archive 4.7.1 TarEncoder behavior), so
/// extraction recreates them as symlinks to the stored target.
Future<List<int>> buildPayloadArchive({
  required String bundlePath,
  String? iconPath,
  required String manifestJson,
}) async {
  final archive = Archive()
    ..add(ArchiveFile.string('manifest.json', manifestJson));
  _addTree(archive, 'bundle', Directory(bundlePath));
  if (iconPath != null) {
    final iconFile = File(iconPath);
    archive.add(
      ArchiveFile.bytes(
          'icon/${p.basename(iconPath)}', await iconFile.readAsBytes()),
    );
  }
  return GZipEncoder().encodeBytes(TarEncoder().encodeBytes(archive));
}

/// Recursively adds the tree at [dir] to [archive] under the prefix [prefix].
/// Symlinks are stored as symlink entries (not followed); files store their
/// bytes; directories get a trailing-slash entry so ordering is unambiguous.
void _addTree(Archive archive, String prefix, Directory dir) {
  for (final entity in dir.listSync(followLinks: false)) {
    final name = '$prefix/${p.basename(entity.path)}';
    if (entity is Link) {
      archive.add(ArchiveFile.symlink(name, entity.targetSync()));
    } else if (entity is Directory) {
      archive.add(ArchiveFile.directory('$name/'));
      _addTree(archive, name, entity);
    } else if (entity is File) {
      archive.add(ArchiveFile.bytes(name, entity.readAsBytesSync()));
    }
  }
}

/// Decompresses and extracts [archiveBytes] into a fresh temp subdirectory
/// under [into], recreating symlinks. Returns the extracted bundle directory,
/// the `manifest.json` contents, and the extracted icon path when present.
Future<(String bundleDir, String manifestJson, String? iconPath)>
    extractPayload({
  required List<int> archiveBytes,
  required Directory into,
}) async {
  final outDir = await into.createTemp('extract_');
  final archive =
      TarDecoder().decodeBytes(GZipDecoder().decodeBytes(archiveBytes));

  String? manifestJson;
  String? iconPath;
  for (final entry in archive) {
    final target = File(p.join(outDir.path, _normalize(entry.name)));
    if (entry.isSymbolicLink) {
      await target.parent.create(recursive: true);
      await Link(target.path).create(entry.symbolicLink!);
      continue;
    }
    if (entry.isDirectory) {
      await Directory(target.path).create(recursive: true);
      continue;
    }
    await target.parent.create(recursive: true);
    final bytes = entry.readBytes();
    if (bytes != null) {
      await target.writeAsBytes(bytes);
    }
    if (entry.name == 'manifest.json') {
      manifestJson = bytes == null ? '' : String.fromCharCodes(bytes);
    } else if (entry.name.startsWith('icon/')) {
      iconPath = target.path;
    }
  }
  return (
    p.join(outDir.path, 'bundle'),
    manifestJson ?? '',
    iconPath,
  );
}

/// Converts an archive `/`-separated name to a platform-local path. Leading
/// `.`, `..` and `/` segments are dropped so no entry can escape the extraction
/// directory (zip-slip guard); the payload is always the exporter's own trusted
/// trailer, but this keeps extraction contained for any crafted input.
String _normalize(String name) => p.joinAll(name
    .split('/')
    .where((seg) => seg.isNotEmpty && seg != '.' && seg != '..'));
