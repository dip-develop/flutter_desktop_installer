import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_desktop_installer/src/pack/archive.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('archive_test_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  // Builds a bundle tree under [bundleRoot]: two real files (one nested), one
  // nested dir, and a symlink to a real file.
  void seedBundle(String bundleRoot) {
    Directory(p.join(bundleRoot, 'sub')).createSync(recursive: true);
    File(p.join(bundleRoot, 'main.bin')).writeAsStringSync('hello');
    File(p.join(bundleRoot, 'sub', 'data.txt')).writeAsStringSync('world');
    Link(p.join(bundleRoot, 'link.txt')).createSync('main.bin');
  }

  test('round-trips bundle tree, manifest and symlink', () async {
    final bundleRoot = p.join(tmp.path, 'bundle');
    Directory(bundleRoot).createSync(recursive: true);
    seedBundle(bundleRoot);
    final manifestJson = '{"platform":"linux","version":1}';

    final bytes = await buildPayloadArchive(
      bundlePath: bundleRoot,
      manifestJson: manifestJson,
    );

    final (bundleDir, manifest, _) =
        await extractPayload(archiveBytes: bytes, into: tmp);

    expect(p.basename(bundleDir), 'bundle');
    expect(bundleDir, startsWith(tmp.path));
    expect(manifest, manifestJson);
    expect(File(p.join(bundleDir, 'main.bin')).readAsStringSync(), 'hello');
    expect(
        File(p.join(bundleDir, 'sub', 'data.txt')).readAsStringSync(), 'world');
    // The symlink is recreated as a symlink to the same target.
    final link = Link(p.join(bundleDir, 'link.txt'));
    expect(link.existsSync(), isTrue);
    expect(Link(p.join(bundleDir, 'link.txt')).targetSync(), 'main.bin');
    expect(File(p.join(bundleDir, 'link.txt')).readAsStringSync(), 'hello');
  });

  test('icon entry is extracted when iconPath is set', () async {
    final bundleRoot = p.join(tmp.path, 'bundle');
    Directory(bundleRoot).createSync(recursive: true);
    File(p.join(bundleRoot, 'app')).writeAsStringSync('bin');
    final iconPath = p.join(tmp.path, 'icon.png');
    File(iconPath).writeAsStringSync('PNG');

    final bytes = await buildPayloadArchive(
      bundlePath: bundleRoot,
      iconPath: iconPath,
      manifestJson: '{"platform":"windows","version":1}',
    );

    final (_, _, extractedIcon) =
        await extractPayload(archiveBytes: bytes, into: tmp);
    expect(extractedIcon, isNotNull);
    final extractedIconPath = extractedIcon!;
    expect(p.basename(extractedIconPath), 'icon.png');
    expect(File(extractedIconPath).readAsStringSync(), 'PNG');
  });

  test('malicious traversal entry names stay under the extraction dir',
      () async {
    final archive = Archive()
      ..add(ArchiveFile.string('../../evil.txt', 'pwned'))
      ..add(ArchiveFile.directory('bundle/'));
    final bytes = GZipEncoder().encodeBytes(TarEncoder().encodeBytes(archive));

    final (bundleDir, _, _) =
        await extractPayload(archiveBytes: bytes, into: tmp);

    // Everything lands under tmp (the traversal segments are dropped), and no
    // file escapes outDir.
    expect(bundleDir, startsWith(tmp.path));
    final escaped = File(p.join(tmp.path, 'evil.txt'));
    expect(escaped.existsSync(), isFalse);
  });
}
