import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';

void main() {
  testWidgets('kakao button renders the official symbol asset', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: lightTheme,
        home: Scaffold(
          body: CustomButton.kakao(text: '카카오로 계속하기', onPressed: () {}),
        ),
      ),
    );

    final image = tester.widget<Image>(
      find.descendant(
        of: find.byKey(const Key('kakao-brand-mark')),
        matching: find.byType(Image),
      ),
    );

    expect(
      (image.image as AssetImage).assetName,
      'assets/brand/social/kakao_mark.png',
    );
  });

  testWidgets('google button renders the official symbol asset', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: lightTheme,
        home: Scaffold(
          body: CustomButton.google(text: 'Google로 계속하기', onPressed: () {}),
        ),
      ),
    );

    final image = tester.widget<Image>(
      find.descendant(
        of: find.byKey(const Key('google-brand-mark')),
        matching: find.byType(Image),
      ),
    );

    expect(
      (image.image as AssetImage).assetName,
      'assets/brand/social/google_mark.png',
    );
  });

  testWidgets('brand buttons use the OS system typeface, not the app font', (
    tester,
  ) async {
    // Kakao requires the per-OS system typeface and Apple uses San Francisco,
    // so these labels must not be forced onto the app's SUIT family.
    for (final button in [
      CustomButton.kakao(text: '카카오로 계속하기', onPressed: () {}),
      CustomButton.google(text: 'Google로 계속하기', onPressed: () {}),
      CustomButton.apple(text: 'Apple로 계속하기', onPressed: () {}),
    ]) {
      await tester.pumpWidget(
        MaterialApp(theme: lightTheme, home: Scaffold(body: button)),
      );

      final label = tester.widget<Text>(find.byType(Text));

      expect(label.style?.fontFamily, isNull);
    }
  });

  testWidgets('kakao container keeps the guideline colour', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: lightTheme,
        home: Scaffold(
          body: CustomButton.kakao(text: '카카오로 계속하기', onPressed: () {}),
        ),
      ),
    );

    final button = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
    final background = button.style?.backgroundColor?.resolve({});

    expect(background, const Color(0xFFFEE500));
  });

  testWidgets('google button stays white on the dark login surface', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: darkTheme,
        home: Scaffold(
          body: CustomButton.google(
            text: 'Google로 계속하기',
            onPressed: () {},
          ),
        ),
      ),
    );

    final button = tester.widget<OutlinedButton>(find.byType(OutlinedButton));
    final background = button.style?.backgroundColor?.resolve({});
    final foreground = button.style?.foregroundColor?.resolve({});

    expect(background, Colors.white);
    expect(foreground, const Color(0xFF1F1F1F));
  });
}
