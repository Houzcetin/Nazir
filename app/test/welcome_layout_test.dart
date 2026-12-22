import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wearable_companion/features/auth/auth_screens.dart';

void main() {
  for (final size in const [Size(1917, 880), Size(1366, 768), Size(390, 844)]) {
    testWidgets('welcome title and button are in view at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: WelcomeScreen()));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.text('Know your usual.')).bottom, lessThan(size.height));
      expect(tester.getRect(find.widgetWithText(FilledButton, 'Continue')).bottom,
        lessThan(size.height));
    });
  }
}
