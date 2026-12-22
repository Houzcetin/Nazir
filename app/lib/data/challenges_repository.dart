import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../features/play/domain/challenges.dart';
import 'daily_metrics.dart';
import 'providers.dart';

/// Duels and team relays. Everything goes through the server's challenge RPCs, which
/// decide what friends may see: points and closed rings only, while both share.
abstract class ChallengesRepository {
  Future<List<Challenge>> fetch(DateTime today);
  Future<CreateResult> create(ChallengeKind kind, ChallengeLength length, List<String> friendIds);
  Future<RespondStatus> respond(int id, {required bool accept});
  Future<void> leave(int id);
  Future<void> markSeen(int id);
}

class SupabaseChallengesRepository implements ChallengesRepository {
  SupabaseChallengesRepository(this._client);
  final SupabaseClient _client;

  @override
  Future<List<Challenge>> fetch(DateTime today) async {
    final rows = await _client.rpc('get_challenges') as List<dynamic>;
    return [for (final row in rows) Challenge.fromJson(Map<String, dynamic>.from(row as Map))];
  }

  @override
  Future<CreateResult> create(
    ChallengeKind kind,
    ChallengeLength length,
    List<String> friendIds,
  ) async {
    final result = await _client.rpc(
      'create_challenge',
      params: {'p_kind': kind.wire, 'p_length': length.wire, 'p_friends': friendIds},
    );
    return CreateResult.fromJson(Map<String, dynamic>.from(result as Map));
  }

  @override
  Future<RespondStatus> respond(int id, {required bool accept}) async {
    final result = await _client.rpc(
      'respond_to_challenge',
      params: {'p_challenge': id, 'p_accept': accept},
    );
    return parseRespondStatus((result as Map)['status']);
  }

  @override
  Future<void> leave(int id) => _client.rpc('leave_challenge', params: {'p_challenge': id});

  @override
  Future<void> markSeen(int id) => _client.rpc('mark_challenge_seen', params: {'p_challenge': id});
}

/// No backend: no challenges.
class NoChallengesRepository implements ChallengesRepository {
  const NoChallengesRepository();
  @override
  Future<List<Challenge>> fetch(DateTime today) async => const [];
  @override
  Future<CreateResult> create(ChallengeKind kind, ChallengeLength length, List<String> friendIds) =>
      throw UnsupportedError('No backend');
  @override
  Future<RespondStatus> respond(int id, {required bool accept}) =>
      throw UnsupportedError('No backend');
  @override
  Future<void> leave(int id) => throw UnsupportedError('No backend');
  @override
  Future<void> markSeen(int id) => throw UnsupportedError('No backend');
}

/// Demo mode: a weekend invite from Deniz, a live duel with Ece, a team relay with
/// Mert and Ece, and a finished duel whose result has not been seen. In memory only.
class DemoChallengesRepository implements ChallengesRepository {
  DemoChallengesRepository();

  List<Challenge>? _items;
  int _nextId = 100;

  static const _me = 'demo-me';

  static DateTime _day(DateTime today, int offset) =>
      DateTime(today.year, today.month, today.day + offset);

  List<Challenge> _seed(DateTime today) {
    final (weekendStart, weekendEnd) = challengeDates(ChallengeLength.weekend, today);
    final yesterday = _day(today, -1);
    return [
      Challenge(
        id: 1,
        kind: ChallengeKind.duel,
        length: ChallengeLength.weekend,
        startsAt: weekendStart,
        endsAt: weekendEnd,
        today: today,
        creatorId: 'demo-deniz',
        myStatus: MemberStatus.invited,
        state: ChallengeState.invite,
        members: const [
          ChallengeMember(userId: _me, isMe: true, status: MemberStatus.invited, points: 0, rings: 0),
          ChallengeMember(userId: 'demo-deniz', displayName: 'Deniz', points: 0, rings: 0),
        ],
      ),
      Challenge(
        id: 2,
        kind: ChallengeKind.duel,
        length: ChallengeLength.twoDays,
        startsAt: yesterday,
        endsAt: today,
        today: today,
        creatorId: _me,
        members: [
          ChallengeMember(
            userId: _me,
            isMe: true,
            points: 164,
            rings: 5,
            today: const ClosedRings(sleep: true, move: true),
            days: {yesterday: 88, today: 76},
          ),
          ChallengeMember(
            userId: 'demo-ece',
            displayName: 'Ece',
            points: 152,
            rings: 5,
            today: const ClosedRings(sleep: true, move: true),
            days: {yesterday: 76, today: 76},
          ),
        ],
      ),
      Challenge(
        id: 3,
        kind: ChallengeKind.team,
        length: ChallengeLength.week,
        startsAt: _day(today, -4),
        endsAt: _day(today, 2),
        today: today,
        creatorId: 'demo-mert',
        target: 42,
        members: const [
          ChallengeMember(userId: _me, isMe: true, rings: 9, points: 241),
          ChallengeMember(userId: 'demo-mert', displayName: 'Mert', rings: 8, points: 220),
          ChallengeMember(userId: 'demo-ece', displayName: 'Ece', rings: 6, points: 198),
        ],
      ),
      Challenge(
        id: 4,
        kind: ChallengeKind.duel,
        length: ChallengeLength.twoDays,
        startsAt: _day(today, -4),
        endsAt: _day(today, -3),
        today: today,
        creatorId: 'demo-deniz',
        state: ChallengeState.finished,
        members: const [
          ChallengeMember(userId: _me, isMe: true, points: 241, outcome: ChallengeOutcome.won),
          ChallengeMember(
            userId: 'demo-deniz',
            displayName: 'Deniz',
            points: 229,
            outcome: ChallengeOutcome.lost,
          ),
        ],
      ),
    ];
  }

  // A local midnight, so day keys match the dates challenges list.
  List<Challenge> _list(DateTime today) => _items ??= _seed(_day(civilDate(today), 0));

  void _replace(int id, Challenge Function(Challenge) change) {
    final items = _items;
    if (items == null) return;
    _items = [for (final c in items) c.id == id ? change(c) : c];
  }

  @override
  Future<List<Challenge>> fetch(DateTime today) async => [
    for (final c in _list(today))
      if (!(c.state == ChallengeState.invite && c.myStatus == MemberStatus.declined)) c,
  ];

  @override
  Future<CreateResult> create(
    ChallengeKind kind,
    ChallengeLength length,
    List<String> friendIds,
  ) async {
    // The seeded day, so the demo stays consistent across midnight (and in tests).
    final today = _items?.firstOrNull?.today ?? _day(civilDate(DateTime.now()), 0);
    final items = _list(today);
    if (ChallengeList(items).atLimit) return const CreateResult(CreateStatus.tooMany);
    final (start, end) = challengeDates(length, today);
    final names = {'demo-ece': 'Ece', 'demo-deniz': 'Deniz', 'demo-mert': 'Mert', 'demo-oguz': 'Oğuz'};
    final id = _nextId++;
    _items = [
      Challenge(
        id: id,
        kind: kind,
        length: length,
        startsAt: start,
        endsAt: end,
        today: today,
        creatorId: _me,
        state: start.isAfter(today) ? ChallengeState.upcoming : ChallengeState.live,
        members: [
          const ChallengeMember(userId: _me, isMe: true, points: 0, rings: 0),
          for (final friend in friendIds)
            ChallengeMember(
              userId: friend,
              displayName: names[friend] ?? 'Friend',
              status: MemberStatus.invited,
              points: 0,
              rings: 0,
            ),
        ],
      ),
      ...items,
    ];
    return CreateResult(CreateStatus.ok, id: id);
  }

  @override
  Future<RespondStatus> respond(int id, {required bool accept}) async {
    final c = ChallengeList(_items ?? const []).byId(id);
    if (c == null || c.state != ChallengeState.invite) return RespondStatus.notInvited;
    if (accept && ChallengeList(_items!).atLimit) return RespondStatus.tooMany;
    final status = accept ? MemberStatus.accepted : MemberStatus.declined;
    _replace(
      id,
      (c) => c.copyWith(
        myStatus: status,
        state: accept
            ? (c.startsAt.isAfter(c.today) ? ChallengeState.upcoming : ChallengeState.live)
            : ChallengeState.invite,
        members: [for (final m in c.members) m.isMe ? m.copyWith(status: status) : m],
      ),
    );
    return RespondStatus.ok;
  }

  @override
  Future<void> leave(int id) async {
    final items = _items;
    if (items == null) return;
    _items = [for (final c in items) if (c.id != id) c];
  }

  @override
  Future<void> markSeen(int id) async => _replace(id, (c) => c.copyWith(resultSeen: true));
}

final challengesRepositoryProvider = Provider<ChallengesRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  return client == null ? const NoChallengesRepository() : SupabaseChallengesRepository(client);
});

/// The user's challenges. Null when signed out or without a backend.
final challengesProvider = FutureProvider<ChallengeList?>((ref) async {
  final today = ref.watch(todayDateProvider);
  final userId = ref.watch(currentUserProvider.select((user) => user?.id));
  if (!ref.watch(backendConfiguredProvider) || userId == null) return null;
  return ChallengeList(await ref.watch(challengesRepositoryProvider).fetch(today));
});
