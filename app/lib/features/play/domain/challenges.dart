/// Challenges between friends: a duel (1 vs 1, most points wins) or a team relay
/// (2 to 5 people close rings together). On the track, 1 point is 1 metre, so a day
/// is worth at most 100 m. The server (public.get_challenges) decides what friends see.
library;

enum ChallengeKind {
  duel('duel'),
  team('team');

  const ChallengeKind(this.wire);
  final String wire;

  static ChallengeKind parse(Object? value) => value == 'team' ? team : duel;
}

enum ChallengeLength {
  twoDays('2days', '2 days', 2),
  weekend('weekend', 'Weekend', 2),
  week('week', '1 week', 7);

  const ChallengeLength(this.wire, this.label, this.days);
  final String wire, label;
  final int days;

  static ChallengeLength parse(Object? value) =>
      values.firstWhere((length) => length.wire == value, orElse: () => twoDays);

  /// Used in titles and buttons: "2-day", "weekend", "1-week".
  String get adjective => switch (this) {
    twoDays => '2-day',
    weekend => 'weekend',
    week => '1-week',
  };
}

/// What the challenge means for the viewer right now.
/// ended: past its last day, waiting a day for late syncs before the result is saved.
enum ChallengeState { invite, upcoming, live, ended, finished, cancelled }

enum MemberStatus { invited, accepted, declined, left }

enum ChallengeOutcome { won, draw, lost, done, missed }

T _parseEnum<T extends Enum>(List<T> values, Object? value, T fallback) =>
    values.firstWhere((item) => item.name == value, orElse: () => fallback);

DateTime _date(Object? value) {
  final parsed = DateTime.parse(value as String);
  return DateTime(parsed.year, parsed.month, parsed.day);
}

/// A number from the RPC; Postgres numerics may arrive as strings.
int? _int(Object? value) => switch (value) {
  num n => n.round(),
  String text => num.tryParse(text)?.round(),
  _ => null,
};

int _daysBetween(DateTime from, DateTime to) =>
    DateTime.utc(to.year, to.month, to.day).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// The first and last day of a new challenge started [today], as the server sets them:
/// 2 days from today, the coming weekend (this one from Saturday), or a week from today.
(DateTime, DateTime) challengeDates(ChallengeLength length, DateTime today) {
  final day = DateTime(today.year, today.month, today.day);
  final start = length == ChallengeLength.weekend
      ? DateTime(day.year, day.month, day.day + (DateTime.saturday - day.weekday + 7) % 7)
      : day;
  return (start, DateTime(start.year, start.month, start.day + length.days - 1));
}

/// A team relay's target: 2 rings a day for each person who joined.
int teamTarget(int people, int days) => 2 * people * days;

/// Today's three rings of a member, closed or not.
class ClosedRings {
  const ClosedRings({this.sleep = false, this.move = false, this.windDown = false});

  factory ClosedRings.fromJson(Map<String, dynamic> json) => ClosedRings(
    sleep: json['sleep'] == true,
    move: json['move'] == true,
    windDown: json['wind_down'] == true,
  );

  final bool sleep, move, windDown;
  int get count => [sleep, move, windDown].where((closed) => closed).length;
}

class ChallengeMember {
  const ChallengeMember({
    required this.userId,
    this.isMe = false,
    this.displayName,
    this.status = MemberStatus.accepted,
    this.visible = true,
    this.points,
    this.rings,
    this.outcome,
    this.today,
    this.days = const {},
  });

  factory ChallengeMember.fromJson(Map<String, dynamic> json) => ChallengeMember(
    userId: json['user_id'] as String,
    isMe: json['is_me'] == true,
    displayName: json['name'] as String?,
    status: _parseEnum(MemberStatus.values, json['status'], MemberStatus.invited),
    visible: json['visible'] == true,
    points: _int(json['points']),
    rings: _int(json['rings']),
    outcome: json['outcome'] == null
        ? null
        : _parseEnum(ChallengeOutcome.values, json['outcome'], ChallengeOutcome.lost),
    today: json['today_rings'] is Map
        ? ClosedRings.fromJson(Map<String, dynamic>.from(json['today_rings'] as Map))
        : null,
    days: {
      if (json['days'] is List)
        for (final day in json['days'] as List)
          _date((day as Map)['date']): _int(day['points']) ?? 0,
    },
  );

  final String userId;
  final bool isMe, visible;
  final String? displayName;
  final MemberStatus status;

  /// Null when this person's numbers are hidden (one of you does not share).
  final int? points, rings;
  final ChallengeOutcome? outcome;
  final ClosedRings? today;

  /// Points per day so far, for the timing board.
  final Map<DateTime, int> days;

  bool get joined => status == MemberStatus.accepted || status == MemberStatus.left;

  String get name {
    if (isMe) return 'You';
    final trimmed = displayName?.trim() ?? '';
    return trimmed.isEmpty ? 'Friend' : trimmed;
  }

  String get initial => isMe ? 'Y' : String.fromCharCode(name.runes.first).toUpperCase();

  ChallengeMember copyWith({
    MemberStatus? status,
    int? points,
    int? rings,
    ChallengeOutcome? outcome,
  }) => ChallengeMember(
    userId: userId,
    isMe: isMe,
    displayName: displayName,
    status: status ?? this.status,
    visible: visible,
    points: points ?? this.points,
    rings: rings ?? this.rings,
    outcome: outcome ?? this.outcome,
    today: today,
    days: days,
  );
}

class Challenge {
  const Challenge({
    required this.id,
    required this.kind,
    required this.length,
    required this.startsAt,
    required this.endsAt,
    required this.today,
    this.creatorId = '',
    this.myStatus = MemberStatus.accepted,
    this.state = ChallengeState.live,
    this.target,
    this.resultSeen = false,
    this.members = const [],
  });

  factory Challenge.fromJson(Map<String, dynamic> json) => Challenge(
    id: _int(json['id']) ?? -1,
    kind: ChallengeKind.parse(json['kind']),
    length: ChallengeLength.parse(json['length']),
    startsAt: _date(json['starts_at']),
    endsAt: _date(json['ends_at']),
    today: _date(json['today']),
    creatorId: json['creator_id'] as String? ?? '',
    myStatus: _parseEnum(MemberStatus.values, json['my_status'], MemberStatus.accepted),
    state: _parseEnum(ChallengeState.values, json['state'], ChallengeState.live),
    target: _int(json['target']),
    resultSeen: json['result_seen'] == true,
    members: [
      for (final member in (json['members'] as List?) ?? const [])
        ChallengeMember.fromJson(Map<String, dynamic>.from(member as Map)),
    ],
  );

  final int id;
  final ChallengeKind kind;
  final ChallengeLength length;
  final DateTime startsAt, endsAt, today;
  final String creatorId;
  final MemberStatus myStatus;
  final ChallengeState state;

  /// A relay's ring target; null for a duel.
  final int? target;
  final bool resultSeen;

  /// The user first, then the others in the order they were invited.
  final List<ChallengeMember> members;

  bool get isDuel => kind == ChallengeKind.duel;
  int get days => _daysBetween(startsAt, endsAt) + 1;

  /// The race distance in metres: 100 a day.
  int get metres => days * 100;

  ChallengeMember? get me {
    for (final member in members) {
      if (member.isMe) return member;
    }
    return null;
  }

  /// Everyone else who is in or invited.
  List<ChallengeMember> get others => [for (final member in members) if (!member.isMe) member];

  ChallengeMember? get creator {
    for (final member in members) {
      if (member.userId == creatorId) return member;
    }
    return null;
  }

  /// A duel's other runner.
  ChallengeMember? get opponent => others.isEmpty ? null : others.first;

  List<ChallengeMember> get joined => [for (final member in members) if (member.joined) member];

  /// Rings the team has closed, counting only people whose numbers the user can see.
  int get teamRings => joined.fold(0, (sum, member) => sum + (member.rings ?? 0));

  int get ringTarget => target ?? teamTarget(joined.length, days);

  bool get teamDone => teamRings >= ringTarget;

  /// The user's lead in a duel (negative when behind), or null if a score is hidden.
  int? get lead {
    final mine = me?.points, theirs = opponent?.points;
    return mine == null || theirs == null ? null : mine - theirs;
  }

  ChallengeOutcome? get myOutcome => me?.outcome;

  /// The finish screen shows once, after the result is saved.
  bool get hasNewResult =>
      state == ChallengeState.finished && !resultSeen && myOutcome != null;

  bool get isOpen =>
      state == ChallengeState.upcoming ||
      state == ChallengeState.live ||
      state == ChallengeState.ended;

  /// "2-day duel with Ece", "Team relay with Mert and Ece".
  String get title {
    final names = [for (final member in others) if (member.status != MemberStatus.declined) member.name];
    final withWho = names.isEmpty
        ? ''
        : ' with ${names.length == 1 ? names.single : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}'}';
    final what = isDuel ? 'duel' : 'relay';
    final prefix = length.adjective;
    return '${prefix[0].toUpperCase()}${prefix.substring(1)} $what$withWho';
  }

  /// A short line about time: "Ends tonight", "3 days left", "Starts Saturday".
  String timeLine(String Function(DateTime) weekday) {
    switch (state) {
      case ChallengeState.invite:
      case ChallengeState.upcoming:
        final until = _daysBetween(today, startsAt);
        return until <= 0 ? 'Starts today' : until == 1 ? 'Starts tomorrow' : 'Starts ${weekday(startsAt)}';
      case ChallengeState.live:
        final left = _daysBetween(today, endsAt);
        return left <= 0 ? 'Ends tonight' : left == 1 ? '1 day left' : '$left days left';
      case ChallengeState.ended:
        return 'Final result tomorrow';
      case ChallengeState.finished:
        return 'Finished';
      case ChallengeState.cancelled:
        return 'Cancelled';
    }
  }

  /// Whether today's points are still coming in for [date].
  bool isCounting(DateTime date) =>
      (state == ChallengeState.live || state == ChallengeState.ended) &&
      _daysBetween(date, today) <= 1 &&
      _daysBetween(date, today) >= 0;

  List<DateTime> get dates => [
    for (var i = 0; i < days; i++) DateTime(startsAt.year, startsAt.month, startsAt.day + i),
  ];

  Challenge copyWith({
    MemberStatus? myStatus,
    ChallengeState? state,
    bool? resultSeen,
    List<ChallengeMember>? members,
  }) => Challenge(
    id: id,
    kind: kind,
    length: length,
    startsAt: startsAt,
    endsAt: endsAt,
    today: today,
    creatorId: creatorId,
    myStatus: myStatus ?? this.myStatus,
    state: state ?? this.state,
    target: target,
    resultSeen: resultSeen ?? this.resultSeen,
    members: members ?? this.members,
  );
}

/// All of the user's challenges, split the way Play shows them.
class ChallengeList {
  const ChallengeList(this.all);
  final List<Challenge> all;

  List<Challenge> get invites => [for (final c in all) if (c.state == ChallengeState.invite) c];
  List<Challenge> get open => [for (final c in all) if (c.isOpen) c];
  List<Challenge> get newResults => [for (final c in all) if (c.hasNewResult) c];
  List<Challenge> get cancelled => [for (final c in all) if (c.state == ChallengeState.cancelled) c];

  /// Open challenges the user has joined count towards the limit of three.
  int get activeCount =>
      open.where((c) => c.myStatus == MemberStatus.accepted).length;
  bool get atLimit => activeCount >= maxActive;

  static const maxActive = 3;

  Challenge? byId(int id) {
    for (final c in all) {
      if (c.id == id) return c;
    }
    return null;
  }
}

enum CreateStatus { ok, tooMany, friendUnavailable }

class CreateResult {
  const CreateResult(this.status, {this.id});

  factory CreateResult.fromJson(Map<String, dynamic> json) => CreateResult(
    switch (json['status']) {
      'ok' => CreateStatus.ok,
      'too_many' => CreateStatus.tooMany,
      _ => CreateStatus.friendUnavailable,
    },
    id: _int(json['id']),
  );

  final CreateStatus status;
  final int? id;

  String get message => switch (status) {
    CreateStatus.ok => 'Invite sent.',
    CreateStatus.tooMany => 'You already have 3 challenges. Finish or leave one first.',
    CreateStatus.friendUnavailable =>
      'One of those friends is not sharing right now, so they cannot join.',
  };
}

enum RespondStatus { ok, expired, tooMany, notInvited }

RespondStatus parseRespondStatus(Object? value) => switch (value) {
  'ok' => RespondStatus.ok,
  'expired' => RespondStatus.expired,
  'too_many' => RespondStatus.tooMany,
  _ => RespondStatus.notInvited,
};

String respondMessage(RespondStatus status) => switch (status) {
  RespondStatus.ok => '',
  RespondStatus.expired => 'This invite has expired.',
  RespondStatus.tooMany => 'You already have 3 challenges. Finish or leave one first.',
  RespondStatus.notInvited => 'This invite is no longer open.',
};
