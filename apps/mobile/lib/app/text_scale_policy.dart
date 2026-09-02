import 'package:flutter/material.dart';

/// Renders [child] at the app's own text scale.
///
/// The layout is a fixed mobile frame with dense trip/expense/schedule cards,
/// so an OS-level font size change would overflow and clip Korean copy. Text
/// sizing therefore comes from the app theme, not from the system setting.
Widget applyAppTextScale(BuildContext context, Widget child) {
  return MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
    child: child,
  );
}
