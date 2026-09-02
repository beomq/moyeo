import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:moyeo/app/app.dart';
import 'package:moyeo/app/app_bootstrap.dart';

void main() async {
  final bootstrap = await bootstrapApp();
  // The layout is designed for a single portrait column on every device, so
  // rotation is locked here as well as in the platform manifests.
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  if (bootstrap case final BootstrapFailure failure) {
    runApp(BootstrapFailureApp(failure: failure));
    return;
  }
  runApp(const ProviderScope(child: MyApp()));
}
