# Changelog

## 0.2.0

- Windows support:
  - Resolve bundle paths for Windows builds and copy the bundle into
    `%LOCALAPPDATA%`.
  - Register a Start Menu `.lnk` shortcut and uninstall support for
    installed Windows apps.
- Windows doctor checks (`doctor` verifies platform prerequisites).
- Destination directory resolution now uses `%LOCALAPPDATA%` on Windows.
- Dependency refresh: `args` ^2.4.0 → ^2.7.0, `logging` ^1.2.0 → ^1.3.0,
  `path` ^1.9.0 → ^1.9.1, `pubspec_parse` ^1.2.0 → ^1.7.0, `yaml` ^3.1.0 →
  ^3.1.4, `lints` ^6.0.0 → ^6.1.0, `test` ^1.25.0 → ^1.33.0.
- Declare desktop-only scope: Android and iOS are never targeted.

## 0.1.0

Initial skeleton release. CLI structure, config schema, and stubbed subcommands.

- Package, CLI executable, and library renamed to `flutter_desktop_installer`.
- pubspec config section renamed to `flutter_desktop_installer:`; the legacy
  `flutter_install:` key is still accepted as a fallback.
- Dependencies upgraded to the latest compatible versions.
