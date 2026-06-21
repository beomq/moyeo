import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:moyeo/app/app.dart';
import 'package:moyeo/app/app_bootstrap.dart';

void main() async {
  await bootstrapApp();
  runApp(const ProviderScope(child: MyApp()));
}
