import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import '../config/schema.dart';

/// A Flutter project discovered by walking up from a starting directory.
class FlutterProject {
  final Directory path;
  final File pubspecFile;
  final FlutterInstallConfig config;

  /// App name: config override, then pubspec `name:`, then directory name.
  final String appName;

  /// Pubspec `name:` — the binary/executable name inside the built bundle.
  /// Null when no pubspec `name:` is present.
  final String? binaryName;

  const FlutterProject({
    required this.path,
    required this.pubspecFile,
    required this.config,
    required this.appName,
    this.binaryName,
  });

  /// Walks up from [startDir] (or the current directory) to the filesystem
  /// root, returning the first ancestor containing a pubspec.yaml with a
  /// `flutter:` section mapping.
  ///
  /// Returns null when no pubspec.yaml is found, when the file cannot be
  /// parsed, or when the `flutter:` section is missing or not a Map.
  /// IO errors are treated the same as a missing pubspec (returns null).
  static FlutterProject? find({Directory? startDir}) {
    var dir = (startDir ?? Directory.current);
    try {
      dir = dir.absolute;
    } catch (_) {
      return null;
    }

    while (true) {
      final pubspec = File(p.join(dir.path, 'pubspec.yaml'));
      try {
        if (pubspec.existsSync()) {
          final parsed = loadYaml(pubspec.readAsStringSync());
          if (parsed is YamlMap) {
            final map = _toStringMap(parsed);
            final flutterSection = map['flutter'];
            if (flutterSection is Map) {
              final config = FlutterInstallConfig.fromYaml(map);
              final name = _stringField(map['name']);
              return FlutterProject(
                path: dir,
                pubspecFile: pubspec,
                config: config,
                appName: config.appName ?? name ?? p.basename(dir.path),
                binaryName: name,
              );
            }
          }
        }
      } catch (_) {
        // Unreadable/unparseable pubspec: keep walking up? No — spec says
        // return null on failure.
        return null;
      }

      final parent = dir.parent;
      if (parent.path == dir.path) return null;
      dir = parent;
    }
  }

  static Map<String, dynamic> _toStringMap(YamlMap map) {
    final out = <String, dynamic>{};
    map.forEach((key, value) {
      if (key is String) out[key] = _unwrap(value);
    });
    return out;
  }

  static dynamic _unwrap(dynamic value) {
    if (value is YamlMap) return _toStringMap(value);
    if (value is YamlList) {
      return value.map(_unwrap).toList(growable: false);
    }
    return value;
  }

  static String? _stringField(dynamic value) {
    if (value == null) return null;
    final s = value.toString().trim();
    return s.isEmpty ? null : s;
  }
}
