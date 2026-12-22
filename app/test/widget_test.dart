import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wearable_companion/features/play/ozzie/ozzie_view.dart';
import 'package:wearable_companion/main.dart';

void main() {
  testWidgets('shell shows Today and switches tabs', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [ambientMotionProvider.overrideWithValue(false)],
      child: const HealthCompanionApp(),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Sleep'), findsOneWidget);
    expect(find.text('Backend not configured'), findsOneWidget);

    expect(find.byType(NavigationDestination), findsNWidgets(5));

    // Without a backend, Play introduces Ozzie and asks to connect.
    await tester.tap(find.byIcon(Icons.emoji_events_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Meet Ozzie, your running buddy'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Export my data'), findsOneWidget);
  });
}
