import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wearable_companion/core/demo/demo_overrides.dart';
import 'package:wearable_companion/data/game_repository.dart';
import 'package:wearable_companion/data/providers.dart';
import 'package:wearable_companion/features/play/domain/game.dart';
import 'package:wearable_companion/features/play/ozzie/ozzie_painter.dart';
import 'package:wearable_companion/features/play/ozzie/ozzie_view.dart';
import 'package:wearable_companion/features/play/ozzie/svg_path.dart';
import 'package:wearable_companion/main.dart';

void main() {
  final today = DateTime(2026, 12, 3, 9);

  Future<void> openPlay(WidgetTester tester, List overrides) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        ...demoOverrides(),
        todayDateProvider.overrideWithValue(today),
        ambientMotionProvider.overrideWithValue(false),
        ...overrides.cast(),
      ],
      child: const HealthCompanionApp(),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('Play'),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('demo: Play shows Ozzie, today\'s rings, the streak and the week', (tester) async {
    await openPlay(tester, []);
    expect(find.text('12-day streak'), findsOneWidget);
    expect(find.text('Ozzie is proud'), findsOneWidget);
    expect(find.text('You closed all three rings yesterday.'), findsOneWidget);
    // On Ozzie's card and on the user's league row.
    expect(find.text('Lv 7 · Jogger'), findsNWidgets(2));
    expect(find.text('190/350 XP'), findsOneWidget);
    expect(find.text('Sleep · closed'), findsOneWidget);
    expect(find.text('Move · 73%'), findsOneWidget);
    expect(find.text('About 2,300 steps to go'), findsOneWidget);
    expect(find.text('Wind-down · tonight'), findsOneWidget);
    expect(find.text('In bed by 23:30'), findsOneWidget);
    // 30 for sleep and 21 for 73 percent of Move.
    expect(find.text('51 / 100 pts'), findsOneWidget);
    expect(find.text('Last 7 days'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('without a connection Play introduces Ozzie', (tester) async {
    await openPlay(tester, [gameProvider.overrideWith((ref) async => null)]);
    expect(find.text('Meet Ozzie, your running buddy'), findsOneWidget);
    expect(find.text('Connect Google Health'), findsOneWidget);
  });

  testWidgets('before the first scored sync Play explains where rings come from', (tester) async {
    await openPlay(tester, [
      gameProvider.overrideWith((ref) async => GameState(today: today, moodReason: 'no_data')),
    ]);
    expect(find.text('Ozzie is feeling good'), findsOneWidget);
    expect(find.textContaining('Your rings appear after your next sync'), findsOneWidget);
    expect(find.textContaining('streak'), findsNothing);
  });

  testWidgets('Reduce Motion holds Ozzie still, so frames settle', (tester) async {
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: const Center(child: OzzieView(mood: OzzieMood.energized, level: 3)),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(OzzieView), findsOneWidget);
  });

  test('rings and character parse the database rows', () async {
    final ring = RingDay.fromJson({
      'date': '2026-12-03',
      'sleep_progress': 1,
      'move_progress': 0.5,
      'wind_down_progress': null,
      'sleep_goal_min': 450,
      'step_goal': 9000,
      'bedtime_target': '00:15',
      'points': 45,
    });
    expect([ring.sleepClosed, ring.move, ring.windDown, ring.closedCount], [true, 0.5, null, 1]);
    expect([ring.stepGoal, ring.bedtimeTarget, ring.points], [9000, '00:15', 45]);

    final demo = await const DemoGameRepository().fetchGame('demo', today);
    expect(demo.todayRings!.points, 51);
    expect(demo.days.length, 7);
    expect(demo.weekPoints, greaterThan(500));
  });

  test('the level curve matches the database', () {
    expect([levelForXp(0), levelForXp(49), levelForXp(50), levelForXp(1049), levelForXp(1050)],
        [1, 1, 2, 6, 7]);
    for (var level = 1; level < 60; level++) {
      expect(levelForXp(xpForLevel(level)), level);
      expect(levelForXp(xpForLevel(level + 1) - 1), level);
    }
    expect(GameState(today: today, level: 7, xp: 1240).levelProgress, (190, 350));
    expect([gearTitle(1), gearTitle(4), gearTitle(10), gearTitle(20), gearTitle(35)],
        ['Rookie', 'Jogger', 'Runner', 'Racer', 'Legend']);
    expect(OzzieMood.parse('sleepy'), OzzieMood.sleepy);
    expect(OzzieMood.parse('unknown'), OzzieMood.content);
  });

  test('path data parses relative curves and arcs', () {
    final bounds = svgPath('M46.5 43a4.5 4.5 0 0 0 9 0z').getBounds();
    expect(bounds.left, closeTo(46.5, 0.01));
    expect(bounds.right, closeTo(55.5, 0.01));
    expect(bounds.bottom, closeTo(47.5, 0.01));
    final head = svgPath('M34 38c-2-18 12-28 26-28 16 0 28 10 26 28-8-8-18-10-26-6-10-4-20-2-26 6z');
    expect(head.getBounds().top, lessThan(15));
    expect(svgPath('M52 110v22M68 110v22').getBounds(), const Rect.fromLTRB(52, 110, 68, 132));
  });

  test('Ozzie paints every mood across his animation', () {
    for (final mood in OzzieMood.values) {
      for (final seconds in [0.0, 0.13, 0.37, 1.1, 4.4]) {
        final recorder = ui.PictureRecorder();
        OzziePainter(mood: mood, seconds: seconds, level: 12)
            .paint(Canvas(recorder), const Size(120, 150));
        recorder.endRecording().dispose();
      }
    }
  });
}
