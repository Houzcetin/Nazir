import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'daily_metrics.dart';
import 'providers.dart';
import 'sex.dart';

export 'sex.dart';

/// The field tests people can do and enter (public.fitness_tests.kind).
enum FitnessTestKind {
  run12min('run_12min'),
  run2400m('run_2400m'),
  walk1600m('walk_1600m');

  const FitnessTestKind(this.code);
  final String code;

  static FitnessTestKind? fromCode(Object? code) =>
      values.where((kind) => kind.code == code).firstOrNull;
}

/// One test result with the inputs its VO2 max came from.
class FitnessTest {
  const FitnessTest({
    required this.kind,
    required this.testedOn,
    required this.sex,
    required this.vo2Max,
    this.id,
    this.distanceM,
    this.durationS,
    this.heartRate,
    this.weightKg,
    this.age,
  });

  /// Null for a row from an unknown kind or with a missing value.
  static FitnessTest? fromJson(Map<String, dynamic> json) {
    final kind = FitnessTestKind.fromCode(json['kind']);
    final sex = Sex.fromCode(json['sex']);
    final vo2 = json['vo2_max'];
    final date = DateTime.tryParse('${json['tested_on']}');
    if (kind == null || sex == null || vo2 is! num || date == null) return null;
    return FitnessTest(
      id: json['id'] as String?,
      kind: kind,
      testedOn: civilDate(date),
      sex: sex,
      vo2Max: vo2.toDouble(),
      distanceM: (json['distance_m'] as num?)?.toInt(),
      durationS: (json['duration_s'] as num?)?.toInt(),
      heartRate: (json['heart_rate'] as num?)?.toInt(),
      weightKg: (json['weight_kg'] as num?)?.toDouble(),
      age: (json['age'] as num?)?.toInt(),
    );
  }

  final String? id;
  final FitnessTestKind kind;
  final DateTime testedOn;
  final Sex sex;

  /// ml/kg/min, rounded to one decimal.
  final double vo2Max;
  final int? distanceM, durationS, heartRate, age;
  final double? weightKg;

  Map<String, dynamic> toInsert(String userId) => {
    'user_id': userId,
    'kind': kind.code,
    'tested_on': _isoDate(testedOn),
    'sex': sex.name,
    'vo2_max': vo2Max,
    'distance_m': ?distanceM,
    'duration_s': ?durationS,
    'heart_rate': ?heartRate,
    'weight_kg': ?weightKg,
    'age': ?age,
  };
}

String _isoDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

abstract class FitnessTestRepository {
  /// Newest first.
  Future<List<FitnessTest>> fetchTests(String userId);
  Future<void> saveTest(String userId, FitnessTest test);
}

class SupabaseFitnessTestRepository implements FitnessTestRepository {
  SupabaseFitnessTestRepository(this._client);
  final SupabaseClient _client;

  @override
  Future<List<FitnessTest>> fetchTests(String userId) async {
    final rows = await _client
        .from('fitness_tests')
        .select(
          'id,kind,tested_on,distance_m,duration_s,heart_rate,weight_kg,age,'
          'sex,vo2_max',
        )
        .eq('user_id', userId)
        .order('tested_on', ascending: false)
        .order('created_at', ascending: false)
        .limit(50);
    return [
      for (final row in rows) ?FitnessTest.fromJson(Map<String, dynamic>.from(row)),
    ];
  }

  @override
  Future<void> saveTest(String userId, FitnessTest test) =>
      _client.from('fitness_tests').insert(test.toInsert(userId));
}

/// Keeps results in memory: demo mode, tests, and builds without a backend.
class InMemoryFitnessTestRepository implements FitnessTestRepository {
  InMemoryFitnessTestRepository([List<FitnessTest> tests = const []])
    : _tests = [...tests];
  final List<FitnessTest> _tests;

  @override
  Future<List<FitnessTest>> fetchTests(String userId) async =>
      [..._tests]..sort((a, b) => b.testedOn.compareTo(a.testedOn));

  @override
  Future<void> saveTest(String userId, FitnessTest test) async =>
      _tests.insert(0, test);
}

final fitnessTestRepositoryProvider = Provider<FitnessTestRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  return client == null
      ? InMemoryFitnessTestRepository()
      : SupabaseFitnessTestRepository(client);
});

/// The user's tests, newest first; empty before health consent.
final fitnessTestsProvider = FutureProvider<List<FitnessTest>>((ref) async {
  final userId = ref.watch(currentUserProvider.select((user) => user?.id));
  if (!ref.watch(backendConfiguredProvider) || userId == null) return const [];
  final profile = await ref.watch(profileProvider.future);
  if (profile?.hasHealthConsent != true) return const [];
  return ref.watch(fitnessTestRepositoryProvider).fetchTests(userId);
});
