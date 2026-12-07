# flutter_desktop_installer

[![CI](https://github.com/dip-develop/flutter_desktop_installer/actions/workflows/ci.yaml/badge.svg)](https://github.com/dip-develop/flutter_desktop_installer/actions/workflows/ci.yaml)
[![pub version](https://img.shields.io/pub/v/flutter_desktop_installer.svg)](https://pub.dev/packages/flutter_desktop_installer)

A pure-Dart CLI that builds a Flutter desktop app and installs it **locally**
into the host OS — copy the `flutter build` bundle to a platform-local
location and register a launcher/icon. No packaging backends (no snap,
AppImage, flatpak, deb, rpm, MSI).

## Features

- 🔍 **Project discovery** — finds the Flutter project from `pubspec.yaml`
- 🩺 **Prerequisite checks** — `doctor` verifies the Flutter SDK before building
- 🚀 **One-command install** — `flutter build` + copy + `.desktop` launcher
- 🔄 **Update in place** — `update` refreshes an existing install
- 🧹 **Clean uninstall** — removes the bundle and the launcher
- ⚙️ **Zero-config defaults** — sane `~/.local/share/<app>` install with optional `pubspec.yaml` overrides

## Requirements

- Dart SDK `>=3.4.0 <4.0.0`
- Flutter SDK with desktop support enabled
- Linux today; macOS and Windows are planned (see [Roadmap](#roadmap))

## Installation

Activate from [pub.dev](https://pub.dev/packages/flutter_desktop_installer):

```sh
dart pub global activate flutter_desktop_installer
```

Or from a local checkout (development):

```sh
git clone https://github.com/dip-develop/flutter_desktop_installer.git
cd flutter_desktop_installer
dart pub global activate --source path .
```

Make sure your Dart pub global bin directory is on your `PATH`
(`dart pub global` prints the location if you're unsure).

## Usage

Run from inside (or above) a Flutter project directory:

```sh
cd my_flutter_app
flutter_desktop_installer install
```

Global flags: `--help` / `-h`, `--version` / `-v`.

### `doctor`

Check prerequisites (Flutter SDK availability and `flutter doctor`):

```sh
flutter_desktop_installer doctor
```

```text
flutter: ok - Flutter 3.24.0 at /snap/flutter/current/flutter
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

Build (`flutter build linux`) and install the app locally:

```sh
flutter_desktop_installer install
```

```text
Installed my_app to /home/user/.local/share/my_app
Launcher: /home/user/.local/share/applications/my_app.desktop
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

### Exit codes

| Code | Meaning |
|------|---------|
| 0 | Success |
| 64 | Usage error or no Flutter project found |
| 69 | Unsupported platform (non-Linux host) |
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
| `icon` | string | none | Icon path used for the launcher entry |
| `installFolderName` | string | app name | Folder name created under `~/.local/share` |
| `installPath` | string | none | Full destination override (absolute path); wins over everything below |
| `dest` | string | none | Destination placeholder; wins over `installFolderName` |

Destination resolution precedence:

```text
installPath  >  dest  >  ~/.local/share/<installFolderName>  >  ~/.local/share/<appName>
```

The `.desktop` launcher is always written to `~/.local/share/applications/`
so `install` and `uninstall` always agree on where it lives.

See [`example/pubspec.example.yaml`](example/pubspec.example.yaml) for a full example.

## Supported platforms

| Platform | Status |
|----------|--------|
| Linux | ✅ Supported |
| macOS | 🚧 Planned |
| Windows | 🚧 Planned |

On a non-Linux host, commands exit with code **69** and print
`Linux-only for now`.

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
- [ ] macOS support
- [ ] Windows support

## License

See [LICENSE](LICENSE) for details.