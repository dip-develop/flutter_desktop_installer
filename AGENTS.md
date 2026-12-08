# AGENTS.md

## Conventions

- Pure Dart (no Flutter dependency). Dart SDK `>=3.4.0 <4.0.0`.
- Files under `lib/src/` are private; public API lives in `lib/flutter_desktop_installer.dart`.

## Scope

Desktop platforms only (Linux/macOS/Windows); never target Android or iOS.

## Commands

- `dart pub get` — install dependencies
- `dart analyze --fatal-warnings` — must pass clean
- `dart test` — smoke tests

## Architecture

See `lib/src/README.md`. CLI uses `package:args`; the doctor/info/install/
update/uninstall subcommands are wired for Linux, macOS and Windows (process
runner and installer factory are injectable for testing).

## Local-only policy

Local install only: copy the `flutter build` bundle into a platform-local
location and register a launcher/icon. No packaging backends (snap, AppImage,
flatpak, deb, rpm, MSI).

## Roadmap

Linux, macOS and Windows install done.
