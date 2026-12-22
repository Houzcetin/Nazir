import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../features/play/domain/friends.dart';
import '../features/play/domain/game.dart';
import 'daily_metrics.dart';
import 'providers.dart';

/// Friends, invites and high-fives. The server decides what a friend may see
/// (public.get_friend_board): game fields only, and only when both people share.
abstract class FriendsRepository {
  Future<FriendBoard> fetchBoard(String userId, DateTime today);
  Future<FriendInvite> createInvite();
  Future<InviteResult> acceptInvite(String code);

  /// True for a new high-five, false if one was already sent today.
  Future<bool> highFive(String friendId);
  Future<void> removeFriend(String friendId);
  Future<void> setSharing(String userId, bool on);
  Future<void> setDisplayName(String userId, String name);
}

class SupabaseFriendsRepository implements FriendsRepository {
  SupabaseFriendsRepository(this._client);
  final SupabaseClient _client;

  @override
  Future<FriendBoard> fetchBoard(String userId, DateTime today) async {
    final rows = await _client.rpc('get_friend_board') as List<dynamic>;
    return FriendBoard(
      today: civilDate(today),
      rows: [for (final row in rows) FriendRow.fromJson(Map<String, dynamic>.from(row as Map))],
    );
  }

  @override
  Future<FriendInvite> createInvite() async {
    final rows = await _client.rpc('create_friend_invite') as List<dynamic>;
    final row = Map<String, dynamic>.from(rows.single as Map);
    return FriendInvite(
      code: row['code'] as String,
      expiresAt: DateTime.parse(row['expires_at'] as String),
    );
  }

  @override
  Future<InviteResult> acceptInvite(String code) async {
    final result = await _client.rpc('accept_friend_invite', params: {'invite_code': code});
    return InviteResult.fromJson(Map<String, dynamic>.from(result as Map));
  }

  @override
  Future<bool> highFive(String friendId) async =>
      await _client.rpc('send_high_five', params: {'friend_id': friendId}) == true;

  @override
  Future<void> removeFriend(String friendId) =>
      _client.rpc('remove_friend', params: {'friend_id': friendId});

  @override
  Future<void> setSharing(String userId, bool on) => _client
      .from('consent_events')
      .insert({'user_id': userId, 'kind': 'friend_sharing', 'granted': on});

  @override
  Future<void> setDisplayName(String userId, String name) =>
      _client.from('profiles').update({'display_name': name}).eq('user_id', userId);
}

/// No backend: an empty board.
class NoFriendsRepository implements FriendsRepository {
  const NoFriendsRepository();
  @override
  Future<FriendBoard> fetchBoard(String userId, DateTime today) async =>
      FriendBoard(today: civilDate(today));
  @override
  Future<FriendInvite> createInvite() => throw UnsupportedError('No backend');
  @override
  Future<InviteResult> acceptInvite(String code) => throw UnsupportedError('No backend');
  @override
  Future<bool> highFive(String friendId) => throw UnsupportedError('No backend');
  @override
  Future<void> removeFriend(String friendId) => throw UnsupportedError('No backend');
  @override
  Future<void> setSharing(String userId, bool on) => throw UnsupportedError('No backend');
  @override
  Future<void> setDisplayName(String userId, String name) => throw UnsupportedError('No backend');
}

/// Demo mode: a small league that changes as you play with it, in memory only.
class DemoFriendsRepository implements FriendsRepository {
  DemoFriendsRepository();

  static const demoCode = '7K4QM2XB';
  bool _sharing = true;
  String _name = 'Aleksandr Gordeev';
  final Set<String> _highFived = {};
  final List<FriendRow> _friends = [
    const FriendRow(
      userId: 'demo-ece',
      displayName: 'Ece',
      level: 9,
      mood: OzzieMood.energized,
      pointsToday: 64,
      pointsWeek: 412,
      streak: 21,
      sleep: 1,
      move: 0.9,
      highFivedMe: true,
    ),
    const FriendRow(
      userId: 'demo-deniz',
      displayName: 'Deniz',
      level: 6,
      mood: OzzieMood.content,
      pointsToday: 48,
      pointsWeek: 351,
      streak: 5,
      sleep: 0.8,
      move: 0.7,
      windDown: 1,
    ),
    const FriendRow(
      userId: 'demo-mert',
      displayName: 'Mert',
      level: 4,
      mood: OzzieMood.sleepy,
      pointsWeek: 290,
      streak: 2,
      sleep: 0.6,
    ),
    const FriendRow(userId: 'demo-hidden', visible: false, sharing: false),
  ];

  @override
  Future<FriendBoard> fetchBoard(String userId, DateTime today) async => FriendBoard(
    today: civilDate(today),
    rows: [
      FriendRow(
        userId: userId,
        isMe: true,
        sharing: _sharing,
        displayName: _name,
        level: 7,
        mood: OzzieMood.proud,
        pointsToday: 51,
        pointsWeek: 388,
        streak: 12,
        sleep: 1,
        move: 0.73,
        highFivesReceived: _sharing ? 1 : 0,
      ),
      for (final friend in _friends)
        if (_sharing || !friend.visible)
          friend.copyWith(highFivedByMe: _highFived.contains(friend.userId))
        else
          FriendRow(userId: friend.userId, visible: false, sharing: false),
    ],
  );

  @override
  Future<FriendInvite> createInvite() async => FriendInvite(
    code: demoCode,
    expiresAt: DateTime.now().add(const Duration(days: 7)),
  );

  @override
  Future<InviteResult> acceptInvite(String code) async {
    final normalized = normalizeInviteCode(code);
    if (normalized == demoCode) return const InviteResult(InviteStatus.self);
    if (!RegExp(r'^[2-9A-HJKMNP-Z]{8}$').hasMatch(normalized)) {
      return const InviteResult(InviteStatus.invalid);
    }
    if (_friends.any((friend) => friend.userId == 'demo-oguz')) {
      return const InviteResult(InviteStatus.alreadyFriends, friendName: 'Oğuz');
    }
    _friends.insert(
      0,
      const FriendRow(
        userId: 'demo-oguz',
        displayName: 'Oğuz',
        level: 3,
        mood: OzzieMood.energized,
        pointsToday: 30,
        pointsWeek: 120,
        streak: 1,
        move: 1,
      ),
    );
    return const InviteResult(InviteStatus.ok, friendName: 'Oğuz');
  }

  @override
  Future<bool> highFive(String friendId) async => _highFived.add(friendId);

  @override
  Future<void> removeFriend(String friendId) async =>
      _friends.removeWhere((friend) => friend.userId == friendId);

  @override
  Future<void> setSharing(String userId, bool on) async => _sharing = on;

  @override
  Future<void> setDisplayName(String userId, String name) async => _name = name;
}

final friendsRepositoryProvider = Provider<FriendsRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  return client == null ? const NoFriendsRepository() : SupabaseFriendsRepository(client);
});

/// The friends league. Null when signed out or without a backend.
final friendBoardProvider = FutureProvider<FriendBoard?>((ref) async {
  final today = ref.watch(todayDateProvider);
  final userId = ref.watch(currentUserProvider.select((user) => user?.id));
  if (!ref.watch(backendConfiguredProvider) || userId == null) return null;
  return ref.watch(friendsRepositoryProvider).fetchBoard(userId, today);
});

/// The user's open invite, created on first view and reused by the server after.
final friendInviteProvider = FutureProvider.autoDispose<FriendInvite>(
  (ref) => ref.watch(friendsRepositoryProvider).createInvite(),
);
