# Example configuration

Add the `flutter_desktop_installer:` section to your project's `pubspec.yaml`:

```yaml
flutter_desktop_installer:
  appName: my_app
  icon: assets/icon.png
  installFolderName: my_app  # the folder name created under the install base
  installPath: ~/.local/share/my_app  # full destination (defaults to the platform-appropriate base via installFolderName when omitted)
```
