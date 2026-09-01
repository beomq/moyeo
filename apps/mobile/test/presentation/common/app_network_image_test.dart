import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/presentation/common_widgets/app_network_image.dart';

void main() {
  testWidgets('forwards authenticated headers to the image request', (
    tester,
  ) async {
    // Given
    const headers = <String, String>{
      'Authorization': 'Bearer fixture-token',
      'apikey': 'fixture-publishable-key',
    };

    // When
    await tester.pumpWidget(
      MaterialApp(
        home: AppNetworkImage(
          imageUrl: 'https://fixture.example/photo',
          httpHeaders: headers,
        ),
      ),
    );

    // Then
    final image = tester.widget<CachedNetworkImage>(
      find.byType(CachedNetworkImage),
    );
    expect(image.httpHeaders, headers);
  });
}
