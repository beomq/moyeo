import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Keeps the theme's font sizes as a floor and allows up to 20% enlargement.
Widget applyAppTextScale(BuildContext context, Widget child) {
  final data = MediaQuery.of(context);
  return MediaQuery(
    data: _AppMediaQueryData(data, _AppTextScaler(data.textScaler)),
    child: child,
  );
}

// TextScaler.clamp would give the same sizes. But Flutter 3.41 stops a debug
// build when a widget such as BottomNavigationBar then holds its own text at
// 100%, because the two ranges meet in a single point.
class _AppTextScaler extends TextScaler {
  const _AppTextScaler(this.system);

  final TextScaler system;

  @override
  double scale(double fontSize) =>
      system.scale(fontSize).clamp(fontSize, fontSize * 1.2).toDouble();

  @override
  double get textScaleFactor => scale(14) / 14;

  @override
  bool operator ==(Object other) =>
      other is _AppTextScaler && other.system == system;

  @override
  int get hashCode => system.hashCode;
}

// Flutter 3.41 compares only the estimated scale in MediaQueryData. Two
// different curves can both report 1.2 while scaling larger text differently.
// Keep the scaler in equality even when Scaffold or SafeArea copies the data.
class _AppMediaQueryData extends MediaQueryData {
  _AppMediaQueryData(MediaQueryData data, TextScaler scaler)
    : super(
        size: data.size,
        devicePixelRatio: data.devicePixelRatio,
        textScaler: scaler,
        platformBrightness: data.platformBrightness,
        padding: data.padding,
        viewInsets: data.viewInsets,
        systemGestureInsets: data.systemGestureInsets,
        viewPadding: data.viewPadding,
        alwaysUse24HourFormat: data.alwaysUse24HourFormat,
        accessibleNavigation: data.accessibleNavigation,
        invertColors: data.invertColors,
        highContrast: data.highContrast,
        onOffSwitchLabels: data.onOffSwitchLabels,
        disableAnimations: data.disableAnimations,
        boldText: data.boldText,
        supportsAnnounce: data.supportsAnnounce,
        navigationMode: data.navigationMode,
        gestureSettings: data.gestureSettings,
        displayFeatures: data.displayFeatures,
        supportsShowingSystemContextMenu: data.supportsShowingSystemContextMenu,
        lineHeightScaleFactorOverride: data.lineHeightScaleFactorOverride,
        letterSpacingOverride: data.letterSpacingOverride,
        wordSpacingOverride: data.wordSpacingOverride,
        paragraphSpacingOverride: data.paragraphSpacingOverride,
      );

  @override
  bool operator ==(Object other) =>
      other is _AppMediaQueryData &&
      super == other &&
      textScaler == other.textScaler;

  @override
  int get hashCode => Object.hash(super.hashCode, textScaler);

  @override
  MediaQueryData copyWith({
    Size? size,
    double? devicePixelRatio,
    double? textScaleFactor,
    TextScaler? textScaler,
    Brightness? platformBrightness,
    EdgeInsets? padding,
    EdgeInsets? viewPadding,
    EdgeInsets? viewInsets,
    EdgeInsets? systemGestureInsets,
    bool? alwaysUse24HourFormat,
    bool? highContrast,
    bool? onOffSwitchLabels,
    bool? disableAnimations,
    bool? invertColors,
    bool? accessibleNavigation,
    bool? boldText,
    bool? supportsAnnounce,
    NavigationMode? navigationMode,
    DeviceGestureSettings? gestureSettings,
    List<ui.DisplayFeature>? displayFeatures,
    bool? supportsShowingSystemContextMenu,
  }) {
    assert(textScaleFactor == null || textScaler == null);
    final copy = super.copyWith(
      size: size,
      devicePixelRatio: devicePixelRatio,
      textScaler:
          textScaleFactor == null
              ? textScaler
              : TextScaler.linear(textScaleFactor),
      platformBrightness: platformBrightness,
      padding: padding,
      viewPadding: viewPadding,
      viewInsets: viewInsets,
      systemGestureInsets: systemGestureInsets,
      alwaysUse24HourFormat: alwaysUse24HourFormat,
      highContrast: highContrast,
      onOffSwitchLabels: onOffSwitchLabels,
      disableAnimations: disableAnimations,
      invertColors: invertColors,
      accessibleNavigation: accessibleNavigation,
      boldText: boldText,
      supportsAnnounce: supportsAnnounce,
      navigationMode: navigationMode,
      gestureSettings: gestureSettings,
      displayFeatures: displayFeatures,
      supportsShowingSystemContextMenu: supportsShowingSystemContextMenu,
    );
    return _AppMediaQueryData(copy, copy.textScaler);
  }
}
