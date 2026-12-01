@TestOn('browser')
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimarket_flutter/core/widgets/product_card.dart';

// Run against the local API, which serves the user's already uploaded photos.
void main() {
  const photo = String.fromEnvironment('QA_PHOTO_URL');
  testWidgets('uploaded photo and thumbnail survive leaving and returning',
      (tester) async {
    expect(photo, isNotEmpty, reason: 'Pass QA_PHOTO_URL to this browser check');
    for (final thumbnail in [false, true, true]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(
        width: 250, height: 250,
        child: ProductPhoto(url: photo, thumbnail: thumbnail),
      ))));
      for (var attempt = 0; attempt < 100; attempt++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (find.byType(RawImage).evaluate().any((element) =>
            (element.widget as RawImage).image != null)) {
          break;
        }
      }
      expect(find.byType(RawImage).evaluate().any((element) =>
          (element.widget as RawImage).image != null), isTrue,
          reason: 'Photo did not render; thumbnail=$thumbnail');
      expect(tester.takeException(), isNull);
    }
  }, skip: photo.isEmpty);
}
