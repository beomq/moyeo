import 'dart:io';

import 'package:flutter/services.dart';

import 'flutter_sdk.dart';

Future<void> loadGoldenFonts() async {
  final suit = FontLoader('SUIT');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    suit.addFont(rootBundle.load('assets/fonts/SUIT-$weight.ttf'));
  }
  await suit.load();

  final icons = FontLoader('MaterialIcons');
  icons.addFont(
    File(materialIconsFontPath).readAsBytes().then(ByteData.sublistView),
  );
  await icons.load();
}
