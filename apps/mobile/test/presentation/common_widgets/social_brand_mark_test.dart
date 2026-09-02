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
      find.byKey(const Key('kakao-brand-mark')),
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
      find.byKey(const Key('google-brand-mark')),
    );

    expect(
      (image.image as AssetImage).assetName,
      'assets/brand/social/google_mark.png',
    );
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
}
