import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

abstract interface class NativeThemeSync {
  Future<void> apply(ThemeMode mode);
}

final class MethodChannelNativeThemeSync implements NativeThemeSync {
  const MethodChannelNativeThemeSync();

  static const MethodChannel _channel = MethodChannel(
    'com.beomseok.moyeo/theme',
  );

  @override
  Future<void> apply(ThemeMode mode) async {
    if (!Platform.isAndroid) return;
    await _channel.invokeMethod<void>('setApplicationNightMode', mode.name);
  }
}
