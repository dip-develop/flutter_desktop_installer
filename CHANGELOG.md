# Changelog

## 0.5.0

- `doctor` hints when a newer tool version is available on pub.dev.
- New `list` command: shows the per-user install registry with each installed
  app's name, destination and version.
- New `install`/`update --launch` flag: starts the app after a successful
  install or update.
- Documented the upgrade process in the README, including how to re-run the
  latest installer.

## 0.4.0

- New `export` command: builds the app and packages the bundle into a single
  self-extracting installer binary (the installer executable with the bundle
  embedded). The target machine needs no Flutter or Dart SDK.
- Export is per-OS: build one installer per target OS on a machine of that OS.
  A manifest records the platform it was built for; running an installer on a
  mismatched host exits with code 69.
- New `--release`/`--debug`/`--profile` build-mode flags and `-o`/`--output`
  for `export`.

## 0.3.0

- `.desktop` launcher values no longer wrapped in literal quotes (fixes
  Exec/Name/Icon per the spec; Exec quotes only reserved characters).
- Default app icon:
  - Embedded neutral placeholder PNG written by Linux when no icon is
    configured.
  - Relative `icon:` paths resolved against the project root.
  - Windows honors `.ico` only.
- Config-change detection on update:
  - Persists install state.
  - Update/install clean up the old launcher and destination when the config
    changes.
  - `update` on a fresh install warns and installs.
- Install progress output: copy-progress lines and a build-phase heartbeat.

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
