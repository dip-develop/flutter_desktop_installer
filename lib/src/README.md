# lib/src map

- `cli/runner.dart` — CliRunner (package:args), platform-gated subcommands (doctor/info/install/update/uninstall/export; Linux, macOS and Windows wired, unrecognized hosts exit 69 printing `unsupported platform`), exit codes. Injectable `ProcessRunner`, installer factory and host platform for tests. The install/update path emits build phase + progress messages.
- `cli/progress.dart` — heartbeat helper that prints periodic "still building" lines while `flutter build` runs (Stopwatch-based elapsed).
- `config/schema.dart` — `flutter_desktop_installer:` pubspec config model (legacy `flutter_install:` key still accepted); `resolveDest` with platform-aware defaults.
- `discovery/project.dart` — walk up to find Flutter project; exposes `appName` (display) and `binaryName` (pubspec `name:`).
- `host/platform.dart` — PlatformKind enum + buildTarget/defaultDest.
- `prerequisites/doctor.dart` — platform-aware prerequisite checks (Linux and Windows: flutter + flutter doctor; macOS adds xcode-select/cmake/ninja); defines the `ProcessRunner` typedef.
- `builder/builder.dart` — `flutter build` invocation; resolves the bundle path from the "✓ Built" stdout line or by probing conventional output locations (macOS: walks up to the enclosing `.app`; Windows: `build/windows/x64/runner/Release`).
- `installer/installer.dart` — DesktopInstaller contract + Linux, macOS and Windows backends (staging-copy + atomic swap, dangerous-path guards; config-change detection with post-swap cleanup of the previous launcher/destination; macOS adds Launch Services registration and PlistBuddy icon wiring; Windows adds a best-effort Start Menu shortcut via PowerShell `WScript.Shell`).
- `installer/copy.dart` — shared installer helpers: directory copy, path guard, stale-dir purge, stage-and-swap, and the `CopyProgress` copy-phase counter.
- `installer/state.dart` — `InstallState` metadata written into the install destination; `tryParse` reads it for config-change detection and uninstall fallback.
- `installer/default_icon.dart` — the neutral placeholder PNG embedded when a Linux install has no configured icon.
- `pack/payload.dart` — payload framing: appends a gzip-compressed bundle followed by a fixed-length trailer (payload length + magic) to a copy of the running installer executable.
- `pack/archive.dart` — builds the tar/gzip payload: `manifest.json` at root, the bundle tree under `bundle/`, optional icon under `icon/`; symlinks stored and recreated, never flattened.
- `pack/manifest.dart` — `InstallManifest` metadata (app/binary name, platform, build mode, build target) serialized to `manifest.json` and rehydrated on install; rejects newer schema versions.
- `pack/export.dart` — `export` command: builds the bundle, packages it into the self-extracting payload, and writes the installer binary.
- `pack/from_manifest.dart` — installs a payload's extracted bundle by rehydrating the manifest (mirrors the tail of `_InstallCommand.run`).
- `reporting/logger.dart` — AppLogger (quiet by default; optional StringSink).
- `version.dart` — packageVersion constant.