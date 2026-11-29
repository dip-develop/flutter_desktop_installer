# flutter_install_app

A pure-Dart CLI that, run from inside a Flutter project directory, builds the
desktop app and installs it locally into the host OS (Linux first, then
macOS/Windows).

## Install

```sh
dart pub global activate flutter_install_app
```

## Install (dev)

From a local checkout of this repository:

```sh
dart pub global activate --source path .
```

## Usage

```sh
cd my_flutter_app
flutter_install_app --help
flutter_install_app install
```

Subcommands: `install`, `update`, `uninstall`, `doctor`, `info`.

Global flags: `--help` / `-h`, `--version` / `-v`.

## Config

Add a `flutter_install:` section to your project's `pubspec.yaml`:

```yaml
flutter_install:
  appName: my_app
  icon: assets/icon.png
  installFolderName: my_app   # folder name created under the install base
  installPath: ~/.local/share/my_app   # full destination (defaults to the platform-appropriate base via installFolderName when omitted)
```

See `example/pubspec.example.yaml` for a full example.

## Architecture

`bin/flutter_install_app.dart` is a thin entrypoint. `lib/flutter_install_app.dart`
exposes the public API (`CliRunner`, `packageVersion`). Implementation lives in
`lib/src/`, split into modules: cli, config, discovery, host, prerequisites,
builder, installer, reporting. See `lib/src/README.md`.

## Roadmap

- Local install backend (Linux first)
- macOS / Windows support
- Optional launcher/icon registration
