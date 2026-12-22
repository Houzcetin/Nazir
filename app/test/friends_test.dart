import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus/share_plus.dart';
import 'package:wearable_companion/core/demo/demo_overrides.dart';
import 'package:wearable_companion/data/friends_repository.dart';
import 'package:wearable_companion/data/providers.dart';
import 'package:wearable_companion/features/play/domain/friends.dart';
import 'package:wearable_companion/features/play/domain/game.dart';
import 'package:wearable_companion/features/play/ozzie/ozzie_view.dart';
import 'package:wearable_companion/main.dart';

void main() {
  // A Thursday: the league ends on Sunday.
  final today = DateTime(2026, 12, 3, 9);

  FriendRow row(String id, {int week = 0, int day = 0, int streak = 0, bool me = false}) =>
      FriendRow(
        userId: id,
        isMe: me,
        displayName: id,
        pointsWeek: week,
        pointsToday: day,
        streak: streak,
      );

  group('board', () {
    test('rows parse the RPC, numerics as strings included', () {
      final parsed = FriendRow.fromJson({
        'user_id': 'b',
        'is_me': false,
        'visible': true,
        'sharing': true,
        'display_name': ' Bo ',
        'character_name': 'Ozzie',
        'level': 4,
        'mood': 'sleepy',
        'points_today': 30,
        'points_week': 60,
        'streak': 6,
        'sleep_ring': '1.000',
        'move_ring': 0.25,
        'wind_down_ring': null,
        'high_fived_by_me': true,
        'high_fived_me': false,
        'high_fives_received': null,
      });
      expect(parsed.name, 'Bo');
      expect(parsed.initial, 'B');
      expect(parsed.mood, OzzieMood.sleepy);
      expect([parsed.sleep, parsed.move, parsed.windDown], [1.0, 0.25, null]);
      expect(parsed.highFivedByMe, isTrue);
      final hidden = FriendRow.fromJson({'user_id': 'h', 'visible': false});
      expect([hidden.name, hidden.visible, hidden.pointsWeek], ['Friend', false, 0]);
    });

    test('standings rank by the metric, ties put the user first', () {
      final board = FriendBoard(today: today, rows: [
        row('me', week: 100, day: 40, streak: 3, me: true),
        row('Ece', week: 100, day: 20, streak: 9),
        row('Ali', week: 150, day: 40, streak: 1),
        const FriendRow(userId: 'hidden', visible: false),
      ]);
      expect(board.standings(LeagueMetric.week).map((r) => r.name), ['Ali', 'You', 'Ece']);
      expect(board.standings(LeagueMetric.today).map((r) => r.name), ['You', 'Ali', 'Ece']);
      expect(board.standings(LeagueMetric.streak).map((r) => r.name), ['Ece', 'You', 'Ali']);
      expect(board.hiddenFriends, 1);
      expect(board.friends.length, 2);
    });

    test('the chase line names the next person up, or the lead', () {
      String? line(int mine, int theirs) => FriendBoard(today: today, rows: [
        row('me', week: mine, me: true),
        row('Ece', week: theirs),
      ]).chaseLine;
      expect(line(388, 412), '24 pts behind Ece. Closing your Move ring is worth up to 30.');
      expect(line(300, 412), '112 pts behind Ece. Each full day is worth up to 100.');
      expect(line(412, 400), 'You lead Ece by 12 pts. Keep it going.');
      expect(line(400, 400), 'Level with Ece. Any ring today puts you ahead.');
      expect(FriendBoard(today: today, rows: [row('me', me: true)]).chaseLine, isNull);
    });

    test('the league ends on Sunday night', () {
      String left(DateTime day) => FriendBoard(today: day).timeLeft;
      expect(left(DateTime(2026, 11, 30)), '6 days left');
      expect(left(today), '3 days left');
      expect(left(DateTime(2026, 12, 5)), '1 day left');
      expect(left(DateTime(2026, 12, 6)), 'Ends tonight');
    });

    test('invite codes display with a dash and normalize what people type', () {
      final invite = FriendInvite(code: '7K4QM2XB', expiresAt: today.add(const Duration(days: 7)));
      expect(invite.display, '7K4Q-M2XB');
      expect(invite.daysLeft(today), 7);
      expect(invite.daysLeft(today.add(const Duration(days: 6, hours: 1))), 1);
      expect(invite.daysLeft(today.add(const Duration(days: 8))), 0);
      expect(normalizeInviteCode(' 7k4q-m2xb '), '7K4QM2XB');
      expect(
        InviteResult.fromJson({'status': 'ok', 'friend_name': 'Ada'}).message,
        'You and Ada are now friends.',
      );
      expect(InviteResult.fromJson({'status': 'too_many_attempts'}).status, InviteStatus.tooManyAttempts);
      expect(InviteResult.fromJson({'status': 'surprise'}).status, InviteStatus.invalid);
    });
  });

  group('demo', () {
    late List<ShareParams> shared;

    Future<void> openPlay(WidgetTester tester, {List<Override> overrides = const []}) async {
      shared = [];
      tester.view.physicalSize = const Size(780, 1688);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          ...demoOverrides(),
          todayDateProvider.overrideWithValue(today),
          ambientMotionProvider.overrideWithValue(false),
          exportShareProvider.overrideWithValue((params) async => shared.add(params)),
          ...overrides,
        ],
        child: const HealthCompanionApp(),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Play')));
      await tester.pumpAndSettle();
    }

    Future<void> tapText(WidgetTester tester, String text) async {
      await tester.ensureVisible(find.text(text).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(text).first);
      await tester.pumpAndSettle();
    }

    testWidgets('Play shows the league; the league ranks, high-fives and switches metric',
        (tester) async {
      await openPlay(tester);
      expect(find.text('Friends league'), findsOneWidget);
      expect(find.text('3 days left'), findsOneWidget);
      expect(find.text('412 pts'), findsOneWidget);
      expect(
        find.text('24 pts behind Ece. Closing your Move ring is worth up to 30.'),
        findsOneWidget,
      );

      await tapText(tester, 'Friends league');
      expect(find.text('Monday to Sunday · 3 days left'), findsOneWidget);
      expect(find.text('Ece high-fived you today'), findsOneWidget);
      expect(find.text('1 friend has not turned on sharing yet.'), findsOneWidget);
      final names = tester.widgetList<Text>(find.text('Ece')).length +
          tester.widgetList<Text>(find.text('Deniz')).length +
          tester.widgetList<Text>(find.text('Mert')).length;
      expect(names, 3);

      await tester.tap(find.byTooltip('High-five Deniz'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('You high-fived Deniz today'), findsOneWidget);

      await tester.tap(find.descendant(
        of: find.byType(SegmentedButton<LeagueMetric>),
        matching: find.text('Streaks'),
      ));
      await tester.pumpAndSettle();
      expect(find.text('21 days'), findsOneWidget);
      // The high-five stays sent after the rows rebuild.
      expect(find.byTooltip('You high-fived Deniz today'), findsOneWidget);

      await tester.tap(find.descendant(
        of: find.byType(SegmentedButton<LeagueMetric>),
        matching: find.text('Today'),
      ));
      await tester.pumpAndSettle();
      expect(find.textContaining('Rest day so far'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('invite: share the code, join with a friend\'s code', (tester) async {
      await openPlay(tester);
      await tapText(tester, 'Friends league');
      await tester.tap(find.byTooltip('Invite a friend'));
      await tester.pumpAndSettle();

      expect(find.text('7K4Q-M2XB'), findsOneWidget);
      expect(find.text('Works once · expires in 7 days'), findsOneWidget);
      await tester.tap(find.text('Share invite'));
      await tester.pumpAndSettle();
      expect(shared.single.text, contains('7K4Q-M2XB'));

      await tester.enterText(find.widgetWithText(TextField, 'Invite code'), '7k4q-m2xb');
      await tapText(tester, 'Join');
      expect(find.text('That is your own code. Send it to a friend instead.'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'Invite code'), 'oops');
      await tapText(tester, 'Join');
      expect(find.textContaining('That code did not work'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'Invite code'), 'abcd-efgh');
      await tapText(tester, 'Join');
      expect(find.text('You and Oğuz are now friends.'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Oğuz'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('turning sharing off hides friends; on again brings them back', (tester) async {
      await openPlay(tester);
      await tapText(tester, 'Friends league');
      await tester.tap(find.byTooltip('Invite a friend'));
      await tester.pumpAndSettle();

      await tapText(tester, 'Show me on friends\' boards');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Ece'), findsNothing);
      expect(find.text('Turn on sharing to see your friends here.'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Turn on sharing'), findsOneWidget);

      await tapText(tester, 'Turn on sharing');
      await tapText(tester, 'Show me on friends\' boards');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Friends league'), findsOneWidget);
    });

    testWidgets('long-press removes a friend after confirming', (tester) async {
      await openPlay(tester);
      await tapText(tester, 'Friends league');
      await tester.longPress(find.text('Mert'));
      await tester.pumpAndSettle();
      expect(find.text('Remove Mert?'), findsOneWidget);
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(find.text('Mert'), findsNothing);
    });

    testWidgets('without friends Play invites you to start a league', (tester) async {
      await openPlay(tester, overrides: [
        friendBoardProvider.overrideWith(
          (ref) async => FriendBoard(today: today, rows: [row('me', me: true)]),
        ),
      ]);
      expect(find.text('Play with friends'), findsOneWidget);
      await tapText(tester, 'Invite a friend');
      expect(find.text('Play with a friend'), findsOneWidget);
    });
  });
}
