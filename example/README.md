# Example configuration

Add the `flutter_install:` section to your project's `pubspec.yaml`:

```yaml
flutter_install:
  appName: my_app
  icon: assets/icon.png
  installFolderName: my_app  # the folder name created under the install base
  installPath: ~/.local/share/my_app  # full destination (defaults to the platform-appropriate base via installFolderName when omitted)
```
