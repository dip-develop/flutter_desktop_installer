import 'dart:convert';
import 'dart:io';

import 'package:pub_semver/pub_semver.dart';

/// Fetches the latest published version of a package from pub.dev, or `null`
/// when the lookup fails. Injectable so callers can substitute a stub.
typedef LatestVersionFetcher = Future<String?> Function();

/// Queries the pub.dev API for [package]'s `latest` stable version.
///
/// Never throws: any failure (network, timeout, malformed JSON, cast error)
/// returns `null`.
Future<String?> fetchLatestVersion({
  String package = 'flutter_desktop_installer',
}) async {
  final client = HttpClient();
  try {
    final request =
        await client.getUrl(Uri.https('pub.dev', '/api/packages/$package'));
    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();
    final decoded = jsonDecode(body) as Map<String, dynamic>;
    final latest = decoded['latest'] as Map<String, dynamic>;
    return latest['version'] as String;
  } catch (_) {
    return null;
  } finally {
    client.close();
  }
}

/// Returns an update hint when a newer [currentVersion] line is available.
///
/// Returns `null` when [latestVersion] is null, unparseable, not newer than
/// [currentVersion], or any pre-release.
String? packageUpdateHint({
  required String currentVersion,
  required String? latestVersion,
}) {
  if (latestVersion == null) {
    return null;
  }

  Version current;
  Version latest;
  try {
    current = Version.parse(currentVersion);
    latest = Version.parse(latestVersion);
  } on FormatException {
    return null;
  }

  if (latest <= current) {
    return null;
  }
  if (latest.isPreRelease) {
    return null;
  }

  return 'A new version of flutter_desktop_installer is available '
      '($latest). Run: dart install flutter_desktop_installer';
}

/// Mirrors [defaultRunner] naming for the package version lookup.
final LatestVersionFetcher defaultLatestVersionFetcher = fetchLatestVersion;
