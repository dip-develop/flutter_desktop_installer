# lib/src map

- `cli/runner.dart` — CliRunner (package:args), wired Linux subcommands (doctor/info/install/update/uninstall), exit codes. Injectable `ProcessRunner` and installer factory for tests.
- `config/schema.dart` — `flutter_desktop_installer:` pubspec config model (legacy `flutter_install:` key still accepted).
- `discovery/project.dart` — walk up to find Flutter project; exposes `appName` (display) and `binaryName` (pubspec `name:`).
- `host/platform.dart` — PlatformKind enum + buildTarget/defaultDest.
- `prerequisites/doctor.dart` — prerequisite checks; defines the `ProcessRunner` typedef.
- `builder/builder.dart` — `flutter build` invocation; resolves the bundle path from the "✓ Built" stdout line or by probing conventional output locations.
- `installer/installer.dart` — DesktopInstaller contract + Linux backend (staging-copy + atomic swap, XDG layout, dangerous-path guards).
- `reporting/logger.dart` — AppLogger (quiet by default; optional StringSink).
- `version.dart` — packageVersion constant.
