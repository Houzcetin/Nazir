import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wearable_companion/core/demo/demo_overrides.dart';
import 'package:wearable_companion/data/providers.dart';
import 'package:wearable_companion/features/play/domain/challenges.dart';
import 'package:wearable_companion/features/play/ozzie/ozzie_view.dart';
import 'package:wearable_companion/features/play/track/oval_track.dart';
import 'package:wearable_companion/main.dart';

void main() {
  // A Thursday: the coming weekend is Saturday 5 and Sunday 6 December.
  final today = DateTime(2026, 12, 3);

  group('domain', () {
    test('new challenges start today, or on Saturday for a weekend', () {
      (DateTime, DateTime) dates(ChallengeLength length, DateTime day) => challengeDates(length, day);
      expect(dates(ChallengeLength.twoDays, today), (DateTime(2026, 12, 3), DateTime(2026, 12, 4)));
      expect(dates(ChallengeLength.weekend, today), (DateTime(2026, 12, 5), DateTime(2026, 12, 6)));
      expect(dates(ChallengeLength.week, today), (DateTime(2026, 12, 3), DateTime(2026, 12, 9)));
      // On Saturday the weekend is this one; on Sunday it is the next.
      expect(dates(ChallengeLength.weekend, DateTime(2026, 12, 5)).$1, DateTime(2026, 12, 5));
      expect(dates(ChallengeLength.weekend, DateTime(2026, 12, 6)).$1, DateTime(2026, 12, 12));
      // Across a month end.
      expect(dates(ChallengeLength.week, DateTime(2026, 12, 28)).$2, DateTime(2027, 1, 3));
    });

    test('a relay needs two rings a day from each person', () {
      expect(teamTarget(3, 7), 42);
      expect(teamTarget(2, 2), 8);
    });

    test('challenges parse the RPC, hidden numbers included', () {
      final c = Challenge.fromJson({
        'id': 7,
        'kind': 'duel',
        'length': '2days',
        'title': '2-day duel',
        'starts_at': '2026-12-02',
        'ends_at': '2026-12-03',
        'today': '2026-12-03',
        'creator_id': 'me',
        'my_status': 'accepted',
        'state': 'live',
        'result_seen': false,
        'members': [
          {
            'user_id': 'me',
            'is_me': true,
            'name': null,
            'status': 'accepted',
            'visible': true,
            'points': '164',
            'rings': 5,
            'outcome': null,
            'today_rings': {'sleep': true, 'move': false, 'wind_down': true},
            'days': [
              {'date': '2026-12-02', 'points': 88},
              {'date': '2026-12-03', 'points': 76},
            ],
          },
          {
            'user_id': 'ece',
            'is_me': false,
            'name': ' Ece ',
            'status': 'accepted',
            'visible': false,
            'points': null,
            'rings': null,
            'today_rings': null,
            'days': null,
          },
        ],
      });
      expect(c.isDuel, isTrue);
      expect([c.days, c.metres], [2, 200]);
      expect(c.title, '2-day duel with Ece');
      expect(c.me!.points, 164);
      expect(c.me!.today!.count, 2);
      expect(c.me!.days[DateTime(2026, 12, 2)], 88);
      expect(c.opponent!.name, 'Ece');
      expect(c.opponent!.points, isNull);
      expect(c.lead, isNull);
      expect(c.timeLine((_) => ''), 'Ends tonight');
      expect(c.isCounting(DateTime(2026, 12, 3)), isTrue);
    });

    test('the list splits invites, races and new results, and counts the limit', () {
      Challenge make(int id, ChallengeState state, {MemberStatus mine = MemberStatus.accepted}) =>
          Challenge(
            id: id,
            kind: ChallengeKind.duel,
            length: ChallengeLength.twoDays,
            startsAt: today,
            endsAt: today,
            today: today,
            myStatus: mine,
            state: state,
            members: [
              const ChallengeMember(userId: 'me', isMe: true, outcome: ChallengeOutcome.won),
            ],
          );
      final list = ChallengeList([
        make(1, ChallengeState.invite, mine: MemberStatus.invited),
        make(2, ChallengeState.live),
        make(3, ChallengeState.upcoming),
        make(4, ChallengeState.finished),
        make(5, ChallengeState.ended),
      ]);
      expect(list.invites.map((c) => c.id), [1]);
      expect(list.open.map((c) => c.id), [2, 3, 5]);
      expect(list.newResults.map((c) => c.id), [4]);
      expect(list.activeCount, 3);
      expect(list.atLimit, isTrue);
    });

    test('relay stretches take turns, each person as often as their rings', () {
      const a = Colors.red, b = Colors.green, c = Colors.blue;
      expect(relayFills([(3, a), (1, b), (2, c)]), [a, b, c, a, c, a]);
      expect(relayFills([(0, a)]), isEmpty);
    });

    test('create and respond answers map to messages', () {
      expect(CreateResult.fromJson({'status': 'ok', 'id': 9}).id, 9);
      expect(CreateResult.fromJson({'status': 'too_many'}).status, CreateStatus.tooMany);
      expect(CreateResult.fromJson({'status': 'friend_unavailable'}).status, CreateStatus.friendUnavailable);
      expect(parseRespondStatus('expired'), RespondStatus.expired);
      expect(respondMessage(RespondStatus.expired), 'This invite has expired.');
    });
  });

  group('demo', () {
    Future<void> openPlay(WidgetTester tester) async {
      tester.view.physicalSize = const Size(780, 1688);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          ...demoOverrides(),
          todayDateProvider.overrideWithValue(today),
          ambientMotionProvider.overrideWithValue(false),
        ],
        child: const HealthCompanionApp(),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Play')));
      await tester.pumpAndSettle();
    }

    Future<void> tapText(WidgetTester tester, String text) async {
      final target = find.text(text).first;
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    testWidgets('Play shows the invite bib, the new result and both races', (tester) async {
      await openPlay(tester);
      expect(find.text('ENTRY FROM'), findsOneWidget);
      expect(find.text('Deniz'), findsWidgets);
      expect(find.text('WEEKEND DUEL'), findsOneWidget);
      expect(find.text('RESULTS ARE IN'), findsOneWidget);
      expect(find.text('2-day duel with Ece'), findsOneWidget);
      expect(find.text('1-week relay with Mert and Ece'), findsOneWidget);
      expect(find.text('YOUR RACES · 2 OF 3'), findsOneWidget);
      expect(find.text('23/42'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('accepting the invite stamps it and fills the last race slot', (tester) async {
      await openPlay(tester);
      await tester.ensureVisible(find.text('Accept'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Accept'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('ENTERED'), findsOneWidget);
      // The stamp lands, holds for a moment, then the bib becomes a race.
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('ENTRY FROM'), findsNothing);
      expect(find.text('Weekend duel with Deniz'), findsOneWidget);
      expect(find.text('YOUR RACES · 3 OF 3'), findsOneWidget);
      final button = tester.widget<TextButton>(find.widgetWithText(TextButton, 'New challenge'));
      expect(button.onPressed, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a duel shows the lead and the timing board; a relay its legs', (tester) async {
      await openPlay(tester);
      await tapText(tester, '2-day duel with Ece');
      expect(find.text('+12 M'), findsOneWidget);
      expect(find.text('200 M RACE'), findsOneWidget);
      expect(find.text('TIMING BOARD'), findsOneWidget);
      expect(find.text('164 m'), findsOneWidget);
      expect(find.text('152 m'), findsOneWidget);
      expect(find.text('High-five Ece'), findsOneWidget);
      expect(find.text('Leave challenge'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tapText(tester, '1-week relay with Mert and Ece');
      expect(find.text('23/42'), findsOneWidget);
      expect(find.text('19 to go · 2 days left'), findsOneWidget);
      expect(find.text('9 rings'), findsOneWidget);
      expect(find.text('High-five the team'), findsOneWidget);
      await tapText(tester, 'High-five the team');
      expect(find.text('High-fives sent'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the finish swings in the medal and clears the new result', (tester) async {
      await openPlay(tester);
      await tapText(tester, 'See result');
      expect(find.text('YOU WON'), findsOneWidget);
      expect(find.text('You beat Deniz by 12 m.'), findsOneWidget);
      expect(find.text('1 RACE WON'), findsOneWidget);
      await tapText(tester, 'Back to Play');
      expect(find.text('RESULTS ARE IN'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('leaving a duel asks first, then takes it off Play', (tester) async {
      await openPlay(tester);
      await tapText(tester, '2-day duel with Ece');
      await tapText(tester, 'Leave challenge');
      expect(find.text('Leaving counts as a loss. Your points so far stay on the board.'), findsOneWidget);
      await tapText(tester, 'Leave');
      expect(find.text('2-day duel with Ece'), findsNothing);
      expect(find.text('YOUR RACES · 1 OF 3'), findsOneWidget);
    });

    testWidgets('a new duel invites one friend; a relay up to four', (tester) async {
      await openPlay(tester);
      await tapText(tester, 'Decline');
      await tapText(tester, 'New challenge');
      expect(find.text('200 M'), findsOneWidget);
      expect(find.textContaining('50% of a lap'), findsOneWidget);
      await tapText(tester, '1 week');
      expect(find.text('700 M'), findsOneWidget);
      await tapText(tester, '2 days');

      final send = find.widgetWithText(FilledButton, 'Send invite');
      expect(tester.widget<FilledButton>(send).onPressed, isNull);
      await tapText(tester, 'Mert');
      await tapText(tester, 'Ece');
      // A duel keeps only the last pick.
      expect(find.text('Send invite'), findsOneWidget);

      await tapText(tester, 'TEAM RELAY');
      await tapText(tester, 'Mert');
      expect(find.text('Send invites'), findsOneWidget);
      expect(find.text('12 RINGS'), findsOneWidget);
      await tapText(tester, 'Send invites');
      expect(find.text('Invite sent.'), findsOneWidget);
      expect(find.text('2-day relay with Ece and Mert'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
