import 'game.dart';

/// What the league ranks by.
enum LeagueMetric {
  week('This week'),
  today('Today'),
  streak('Streaks');

  const LeagueMetric(this.label);
  final String label;
}

double? _progress(Object? value) => value is num
    ? value.toDouble().clamp(0.0, 1.0)
    : value is String
    ? double.tryParse(value)?.clamp(0.0, 1.0)
    : null;

/// One row of public.get_friend_board(): the user or a friend.
/// A friend's game fields are present only when both people share ([visible]).
class FriendRow {
  const FriendRow({
    required this.userId,
    this.isMe = false,
    this.visible = true,
    this.sharing = true,
    this.displayName,
    this.characterName,
    this.level = 1,
    this.mood = OzzieMood.content,
    this.pointsToday = 0,
    this.pointsWeek = 0,
    this.streak = 0,
    this.sleep,
    this.move,
    this.windDown,
    this.highFivedByMe = false,
    this.highFivedMe = false,
    this.highFivesReceived = 0,
  });

  factory FriendRow.fromJson(Map<String, dynamic> json) => FriendRow(
    userId: json['user_id'] as String,
    isMe: json['is_me'] == true,
    visible: json['visible'] == true,
    sharing: json['sharing'] == true,
    displayName: json['display_name'] as String?,
    characterName: json['character_name'] as String?,
    level: (json['level'] as num?)?.round() ?? 1,
    mood: OzzieMood.parse(json['mood']),
    pointsToday: (json['points_today'] as num?)?.round() ?? 0,
    pointsWeek: (json['points_week'] as num?)?.round() ?? 0,
    streak: (json['streak'] as num?)?.round() ?? 0,
    sleep: _progress(json['sleep_ring']),
    move: _progress(json['move_ring']),
    windDown: _progress(json['wind_down_ring']),
    highFivedByMe: json['high_fived_by_me'] == true,
    highFivedMe: json['high_fived_me'] == true,
    highFivesReceived: (json['high_fives_received'] as num?)?.round() ?? 0,
  );

  final String userId;
  final bool isMe, visible, sharing;
  final String? displayName, characterName;
  final int level;
  final OzzieMood mood;
  final int pointsToday, pointsWeek, streak;
  final double? sleep, move, windDown;
  final bool highFivedByMe, highFivedMe;
  final int highFivesReceived;

  /// "You" for the user; a friend's chosen name otherwise.
  String get name {
    if (isMe) return 'You';
    final trimmed = displayName?.trim() ?? '';
    return trimmed.isEmpty ? 'Friend' : trimmed;
  }

  String get initial => isMe ? 'Y' : String.fromCharCode(name.runes.first).toUpperCase();

  int value(LeagueMetric metric) => switch (metric) {
    LeagueMetric.week => pointsWeek,
    LeagueMetric.today => pointsToday,
    LeagueMetric.streak => streak,
  };

  String valueLabel(LeagueMetric metric) => switch (metric) {
    LeagueMetric.streak => streak == 1 ? '1 day' : '$streak days',
    _ => '${value(metric)} pts',
  };

  FriendRow copyWith({bool? highFivedByMe}) => FriendRow(
    userId: userId,
    isMe: isMe,
    visible: visible,
    sharing: sharing,
    displayName: displayName,
    characterName: characterName,
    level: level,
    mood: mood,
    pointsToday: pointsToday,
    pointsWeek: pointsWeek,
    streak: streak,
    sleep: sleep,
    move: move,
    windDown: windDown,
    highFivedByMe: highFivedByMe ?? this.highFivedByMe,
    highFivedMe: highFivedMe,
    highFivesReceived: highFivesReceived,
  );
}

/// The weekly friends league. The week runs Monday to Sunday.
class FriendBoard {
  const FriendBoard({required this.today, this.rows = const []});

  final DateTime today;
  final List<FriendRow> rows;

  FriendRow? get me {
    for (final row in rows) {
      if (row.isMe) return row;
    }
    return null;
  }

  /// Whether the user shows on friends' boards (and so sees theirs).
  bool get sharing => me?.sharing ?? false;
  bool get hasFriends => rows.any((row) => !row.isMe);
  List<FriendRow> get friends => [for (final row in rows) if (!row.isMe && row.visible) row];

  /// Friends who are not on the board yet: they, or the user, have sharing off.
  int get hiddenFriends => rows.where((row) => !row.isMe && !row.visible).length;

  /// The user and visible friends, best first. Ties keep the user above, then by name.
  List<FriendRow> standings(LeagueMetric metric) {
    final list = [?me, ...friends];
    list.sort((a, b) {
      final byValue = b.value(metric).compareTo(a.value(metric));
      if (byValue != 0) return byValue;
      if (a.isMe != b.isMe) return a.isMe ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  /// Days after today until the league ends on Sunday night.
  int get daysLeft => DateTime.sunday - today.weekday;

  String get timeLeft => switch (daysLeft) {
    0 => 'Ends tonight',
    1 => '1 day left',
    final days => '$days days left',
  };

  /// One line about the race this week, or null without friends on the board.
  String? get chaseLine {
    final table = standings(LeagueMetric.week);
    final mine = table.indexWhere((row) => row.isMe);
    if (mine < 0 || table.length < 2) return null;
    final self = table[mine];
    if (mine == 0) {
      final next = table[1];
      final lead = self.pointsWeek - next.pointsWeek;
      return lead == 0
          ? 'Level with ${next.name}. Any ring today puts you ahead.'
          : 'You lead ${next.name} by $lead pts. Keep it going.';
    }
    final ahead = table[mine - 1];
    final gap = ahead.pointsWeek - self.pointsWeek;
    if (gap == 0) return 'Level with ${ahead.name}. Any ring today puts you ahead.';
    return gap <= 30
        ? '$gap pts behind ${ahead.name}. Closing your Move ring is worth up to 30.'
        : '$gap pts behind ${ahead.name}. Each full day is worth up to 100.';
  }

  /// Friends who high-fived the user in the last day.
  List<String> get highFivedMe => [for (final row in friends) if (row.highFivedMe) row.name];

  FriendBoard withHighFive(String userId) => FriendBoard(
    today: today,
    rows: [
      for (final row in rows) row.userId == userId ? row.copyWith(highFivedByMe: true) : row,
    ],
  );
}

/// The user's open invite.
class FriendInvite {
  const FriendInvite({required this.code, required this.expiresAt});

  final String code;
  final DateTime expiresAt;

  /// "7K4Q-M2XB" for the 8-character codes; older codes as they are.
  String get display => code.length == 8 ? '${code.substring(0, 4)}-${code.substring(4)}' : code;

  int daysLeft(DateTime now) {
    final hours = expiresAt.difference(now).inHours;
    return hours <= 0 ? 0 : (hours / 24).ceil();
  }
}

enum InviteStatus { ok, alreadyFriends, invalid, self, tooManyAttempts, full }

/// The answer to accepting a code.
class InviteResult {
  const InviteResult(this.status, {this.friendName});

  factory InviteResult.fromJson(Map<String, dynamic> json) => InviteResult(
    switch (json['status']) {
      'ok' => InviteStatus.ok,
      'already_friends' => InviteStatus.alreadyFriends,
      'self' => InviteStatus.self,
      'too_many_attempts' => InviteStatus.tooManyAttempts,
      'full' => InviteStatus.full,
      _ => InviteStatus.invalid,
    },
    friendName: json['friend_name'] as String?,
  );

  final InviteStatus status;
  final String? friendName;

  bool get joined => status == InviteStatus.ok;

  String get message {
    final who = friendName?.trim().isNotEmpty == true ? friendName!.trim() : 'your friend';
    return switch (status) {
      InviteStatus.ok => 'You and $who are now friends.',
      InviteStatus.alreadyFriends => 'You and $who are already friends.',
      InviteStatus.self => 'That is your own code. Send it to a friend instead.',
      InviteStatus.tooManyAttempts => 'Too many tries. Please wait an hour and try again.',
      InviteStatus.full => 'One of you has reached 100 friends.',
      InviteStatus.invalid => 'That code did not work. It may be mistyped, used or expired.',
    };
  }
}

/// Trims a typed code to the characters the server compares.
String normalizeInviteCode(String input) =>
    input.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
