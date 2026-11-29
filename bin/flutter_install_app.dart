import 'dart:io';

import 'package:flutter_install_app/flutter_install_app.dart';

Future<void> main(List<String> args) async {
  try {
    final code = await CliRunner().run(args);
    exitCode = code;
  } catch (error) {
    stderr.writeln('Error: $error');
    exitCode = 70;
  }
}
