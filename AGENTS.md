# AGENTS.md

## Conventions

- Pure Dart package (no Flutter dependency). Dart SDK `>=3.4.0 <4.0.0`.
- Public API is only `lib/flutter_desktop_installer.dart` (exports `CliRunner`, `packageVersion`, `AppLogger`, `FlutterInstallConfig`). Everything under `lib/src/` is private to consumers — but this repo's own tests import `src/` directly, which is allowed.
- Desktop platforms only (Linux/macOS/Windows); never target Android or iOS. `PlatformKind` has exactly three values.
- `pubspec.lock` is gitignored; do not commit lock files.
- Config key is `flutter_desktop_installer:` in the target app's pubspec; legacy `flutter_install:` is still accepted (deprecated, new key wins). The class is still named `FlutterInstallConfig` despite the package rename — don't "fix" it.
- Releases touch three files: `pubspec.yaml` `version:`, `lib/src/version.dart` `packageVersion` (asserted equal by `test/version_test.dart`) and a `CHANGELOG.md` section.

## Commands (CI order — all must pass)

1. `dart pub get`
2. `dart format --set-exit-if-changed .`
3. `dart analyze --fatal-warnings`
4. `dart test`

- Single test: `dart test test/<file>.dart`; single test inside a file: `dart test test/<file>.dart --name "..."`.
- Tests are hermetic: no Flutter SDK, no network, no services. Fixtures are created at runtime under `Directory.systemTemp` and removed in teardown (`addTearDown` in most files; `setUp`/`tearDown` in `builder_test.dart`).
- CI runs on ubuntu-latest + windows-latest only (the macOS job was deliberately removed). No codegen/build_runner — there are no generated files.
- Lints are only `package:lints/recommended.yaml`; strictness comes from `--fatal-warnings`, not extra rules.

## Architecture

- Entrypoint `bin/flutter_desktop_installer.dart` is a thin wrapper; real logic is `CliRunner` (package:args `CommandRunner<int>`) in `lib/src/cli/runner.dart`. Module map: `lib/src/README.md`.
- Test seams: `CliRunner({stdout, stderr, processRunner, installerFactory, hostPlatform})` — all injectable, so each OS's wiring is tested on any host. The `ProcessRunner` typedef lives in `lib/src/prerequisites/doctor.dart` (shared by `Doctor` and `AppBuilder`); fakes are hand-written (functions or tiny classes with a `call` method); no mocking libs.
- Exit codes: 0 success; 64 usage error / no Flutter project; 69 unsupported platform (only reachable via non-injectable platform detection — no end-to-end test exists for it); 70 build/install failure. `doctor` returns the report code (0/1).
- Install-destination defaults are duplicated in `lib/src/config/schema.dart` (`resolveDest`) and `lib/src/host/platform.dart` (`defaultDestFor`) with "keep in sync" comments — change both when touching defaults — they are deliberately NOT identical: `resolveDest` also honours `installFolderName`, and its macOS default omits the `.app` suffix that `MacOSInstaller.appBundlePath` adds; `defaultDestFor` currently has no production caller (tests only).
- `AppBuilder.build` never throws; it returns `BuildResult(success: false)` on failure.
- Installers use staging-copy + atomic swap with dangerous-path guards (`lib/src/installer/copy.dart`); symlinks are recreated, never traversed.

## Local-only policy

Local install only: copy the `flutter build` bundle to a platform-local location and register a launcher/icon. No packaging backends (snap, AppImage, flatpak, deb, rpm, MSI, MSIX).

## Git

- Conventional-commit prefixes (`feat:`, `fix:`, `chore:`, `docs:`, `test:`, `ci:`), optionally with `, Refs #<n>`.
- Repo is `main`-only (no `develop`). Publishing is triggered by pushing a `v*` tag (`dart pub publish --force`); the operator handles merges and tags.
