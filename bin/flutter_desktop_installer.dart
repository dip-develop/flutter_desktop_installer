import 'dart:io';

import 'package:flutter_desktop_installer/flutter_desktop_installer.dart';

Future<void> main(List<String> args) async {
  try {
    final code = await CliRunner().run(args);
    exitCode = code;
  } catch (error) {
    stderr.writeln('Error: $error');
    exitCode = 70;
  }
}
