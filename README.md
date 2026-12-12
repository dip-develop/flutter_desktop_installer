# flutter_desktop_installer

[![CI](https://github.com/dip-develop/flutter_desktop_installer/actions/workflows/ci.yaml/badge.svg)](https://github.com/dip-develop/flutter_desktop_installer/actions/workflows/ci.yaml)
[![pub version](https://img.shields.io/pub/v/flutter_desktop_installer.svg)](https://pub.dev/packages/flutter_desktop_installer)

A pure-Dart CLI that builds a Flutter desktop app and installs it **locally**
into the host OS — copy the `flutter build` bundle to a platform-local
location and register a launcher/icon. No packaging backends (no snap,
AppImage, flatpak, deb, rpm, MSI).

## Desktop only

This package installs **desktop** Flutter apps (Linux, macOS, Windows).
It does not target, build, or package for Android or iOS.

## Features

- 🔍 **Project discovery** — finds the Flutter project from `pubspec.yaml`
- 🩺 **Prerequisite checks** — `doctor` verifies the Flutter SDK before building
- 🚀 **One-command install** — `flutter build` + copy + launcher/icon
  (XDG `.desktop` entry on Linux, `.app` bundle on macOS,
  `%LOCALAPPDATA%\<app>` copy + Start Menu `.lnk` on Windows)
- 🔄 **Update in place** — `update` refreshes an existing install
- 🧹 **Clean uninstall** — removes the bundle and the launcher
- 📦 **Export a self-extracting installer** — `export` packages the built bundle
  into a single standalone installer binary the target machine can run without
  any Flutter/Dart SDK
- ⚙️ **Zero-config defaults** — per-platform defaults (`~/.local/share/<app>`
  on Linux, `~/Applications/<app>.app` on macOS, `%LOCALAPPDATA%\<app>` on
  Windows) with optional `pubspec.yaml` overrides

## Requirements

- Dart SDK `>=3.4.0 <4.0.0`
- Flutter SDK with desktop support enabled
- Linux, macOS and Windows supported

## Installation

Install from [pub.dev](https://pub.dev/packages/flutter_desktop_installer):

```sh
dart install flutter_desktop_installer
```

Or from a local checkout (development):

```sh
git clone https://github.com/dip-develop/flutter_desktop_installer.git
cd flutter_desktop_installer
dart install "flutter_desktop_installer@{path: $(pwd)}"
```

`dart install` puts executables in `$DART_DATA_HOME/install/bin`
(`$HOME/.local/state/Dart/install/bin` on Linux by default) and prints the
location; if it is not on your `PATH`, the command prints a warning with the
exact line to add to your shell config.

## Usage

Run from inside (or above) a Flutter project directory:

```sh
cd my_flutter_app
flutter_desktop_installer install
```

Global flags: `--help` / `-h`, `--version` / `-v`.

### `doctor`

Check prerequisites. On Linux and Windows: Flutter SDK availability and
`flutter doctor`. On Windows, `flutter doctor` covers the Visual Studio 2022
"Desktop development with C++" toolchain, so there are deliberately no CMake
or Ninja PATH checks — Flutter builds with the VS-bundled CMake/Ninja, not
whatever is on `PATH`. On macOS it additionally checks the native build
toolchain (`xcode-select`, `cmake`, `ninja`) that `flutter build macos`
requires:

```sh
flutter_desktop_installer doctor
```

```text
flutter: ok - Flutter 3.24.0 at /snap/flutter/current/flutter
flutter_doctor: ok - exit code 0
```

On macOS:

```text
flutter: ok - 3.24
xcode-select: ok - /Library/Developer/CommandLineTools
cmake: ok - cmake version 3.28.1
ninja: ok - 1.11.1
```

On Windows:

```text
flutter: ok - 3.24
flutter_doctor: ok - exit code 0
```

### `info`

Show the detected project and its resolved configuration:

```sh
flutter_desktop_installer info
```

```text
App name: my_app
Path: /home/user/code/my_app
Platform: linux
Config: appName=(default), icon=assets/icon.png, dest=(none), installFolderName=my_app, installPath=(none)
```

### `install`

Build for the host platform (`flutter build linux` / `flutter build macos` /
`flutter build windows`) and install the app locally:

```sh
flutter_desktop_installer install
```

```text
Installed my_app to /home/user/.local/share/my_app
Launcher: /home/user/.local/share/applications/my_app.desktop
```

On Windows:

```text
Installed my_app to C:\Users\user\AppData\Local\my_app
Launcher: C:\Users\user\AppData\Roaming\Microsoft\Windows\Start Menu\Programs\my_app.lnk
```

### `update`

Rebuild and update an existing installation in place:

```sh
flutter_desktop_installer update
```

```text
Updated my_app to /home/user/.local/share/my_app
Launcher: /home/user/.local/share/applications/my_app.desktop
```

### `uninstall`

Remove the installed bundle and its `.desktop` launcher:

```sh
flutter_desktop_installer uninstall
```

```text
Uninstalled my_app
```

### `export`

Build for the host platform and package the bundle into a **single
self-contained installer binary** — the running installer executable with the
built bundle embedded. The resulting file needs **no Flutter or Dart SDK** on
the target machine: running it installs the app locally exactly like `install`.

```sh
flutter_desktop_installer export -o ./dist/my_app
```

The installer is **per-OS**: build one per target OS on a machine of that OS
(`export` packages the host platform's bundle). The embedded manifest records
the platform it was built for, and running an installer on a mismatched host
exits with code **69** (`unsupported platform`).

Flags:

| Flag | Default | Description |
|------|---------|-------------|
| `-o`, `--output` | `<projectDir>/dist/<appName>-<platform>-installer` | Output path for the installer binary |
| `--release` | enabled | Build the app in release mode |
| `--debug` | — | Build the app in debug mode |
| `--profile` | — | Build the app in profile mode |

The mode flags select the build mode. If more than one is given, the most
specific one wins: `--debug` > `--profile` > `--release`.

macOS caveat: the exported `.app` bundle is **unsigned**. Gatekeeper may block
first launch; run the app with "Open Anyway" in System Settings or ad-hoc sign
it (`codesign --force --deep --sign - <path>`).

### Exit codes

| Code | Meaning |
|------|---------|
| 0 | Success |
| 64 | Usage error or no Flutter project found |
| 69 | Unsupported platform |
| 70 | Build or install failure |

## Configuration

Add an optional `flutter_desktop_installer:` section to your project's
`pubspec.yaml`:

```yaml
flutter_desktop_installer:
  appName: my_app              # app/launcher name override
  icon: assets/icon.png        # icon to use for the launcher
  installFolderName: my_app    # folder created under ~/.local/share
  installPath: ~/.local/share/my_app   # full destination override
  dest: /opt/my_app            # destination placeholder
```

The legacy `flutter_install:` key is still accepted as a fallback
(deprecated); the new key wins when both are present.

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| `appName` | string | project name | Human-readable app name used in the launcher |
| `icon` | string | none | Icon path used for the launcher/bundle icon |
| `installFolderName` | string | app name | Folder name under the platform default directory |
| `installPath` | string | none | Full destination override (absolute path); wins over everything below |
| `dest` | string | none | Destination placeholder; wins over `installFolderName` |

Destination resolution precedence:

```text
installPath  >  dest  >  platform default

linux: ~/.local/share/<installFolderName>  >  ~/.local/share/<appName>
macos: ~/Applications/<appName>
windows: %LOCALAPPDATA%/<installFolderName ?? appName>
```

On Linux the `.desktop` launcher is always written to
`~/.local/share/applications/` so `install` and `uninstall` always agree on
where it lives.

### Icon resolution

The `icon` value is resolved against the project root: a relative path such
as `assets/icon.png` is joined to the project directory, while an absolute
path is used as-is. This happens once in the CLI, so the installers and the
recorded install state all agree on the resolved path.

- **Linux** — the icon is written into the `.desktop` launcher's `Icon=` line.
  When no icon is configured, a neutral placeholder PNG is embedded in the
  install directory and used instead, so the launcher never points at a
  missing file.
- **macOS** — the icon file is copied into the `.app` bundle as
  `AppIcon.icns` and registered via `CFBundleIconFile`.
- **Windows** — only `.ico` files are honored (copied into the install
  directory and referenced by the Start Menu shortcut); any other format
  warns and keeps the executable's own icon.

See [`example/pubspec.example.yaml`](example/pubspec.example.yaml) for a full example.

## macOS

`install` runs `flutter build macos` and copies the resulting `.app` bundle
into `~/Applications/<appName>.app` — a user-local location, so no `sudo`
is needed. The bundle is registered with Launch Services (`lsregister`) and
the configured `icon` is copied into the bundle as `AppIcon.icns`
(`CFBundleIconFile` is set with `PlistBuddy`); both steps are best-effort
and only warn on failure.

To install system-wide instead, point `installPath` at `/Applications`:

```yaml
flutter_desktop_installer:
  installPath: /Applications/my_app
```

Prerequisites (checked by `doctor`): Xcode command line tools, CMake and
Ninja — the toolchain `flutter build macos` needs.

## Windows

`install` runs `flutter build windows` and copies the bundle
(`build\windows\x64\runner\Release`) into `%LOCALAPPDATA%\<appName>`
(fallback `%USERPROFILE%\AppData\Local`) — a user-local location, so no
admin rights are needed.

After the copy, a Start Menu shortcut (`<appName>.lnk` under
`%APPDATA%\Microsoft\Windows\Start Menu\Programs`) is created via a
PowerShell `WScript.Shell` `CreateShortcut` script. That step is
best-effort: a failure only warns and never fails the install.

Notes:

- The app relies on the Microsoft Visual C++ runtime (Visual Studio 2022
  "Desktop development with C++" workload); if it fails to start, install
  the VC++ Redistributable.
- `update` copies over the installed directory — a running app holds locks
  on its files and the copy fails, so close the app before updating.
- Per the local-only policy there are no packaging backends (no MSIX, MSI
  or WiX installer projects).

## Supported platforms

| Platform | Status |
|----------|--------|
| Linux | ✅ Supported |
| macOS | ✅ Supported |
| Windows | ✅ Supported |

On an unrecognized host OS, commands exit with code **69** and print
`unsupported platform`.

## Development

```sh
dart pub get
dart format --set-exit-if-changed .
dart analyze --fatal-warnings
dart test
```

`bin/flutter_desktop_installer.dart` is a thin entrypoint; the public API lives
in `lib/flutter_desktop_installer.dart` (`CliRunner`, `packageVersion`,
`FlutterInstallConfig`); implementation lives in private `lib/src/` modules
(cli, config, discovery, host, prerequisites, builder, installer, reporting)
with injectable process runner and installer factory for testing. See
[`lib/src/README.md`](lib/src/README.md) for the architecture.

## Roadmap

- [x] Linux local install (bundle copy + launcher/icon)
- [x] macOS local install (`.app` copy + Launch Services registration)
- [x] Windows support (bundle copy + Start Menu shortcut)

## License

See [LICENSE](LICENSE) for details.