import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'sex.dart';

export 'sex.dart';

/// When the coach moved to its current model provider (back to Claude after a
/// trial on Gemini). Coach consent given before this does not count: people
/// must read the current disclosure and agree again. The server checks the same
/// time (COACH_CONSENT_SINCE).
final coachConsentSince = DateTime.utc(2026, 12, 3, 16, 30);

class Profile {
  const Profile({
    required this.userId,
    required this.timezone,
    this.displayName,
    this.healthConsentAt,
    this.coachConsentAt,
    this.birthYear,
    this.sex,
    this.heightCm,
    this.weightKg,
  });
  factory Profile.fromJson(Map<String, dynamic> json) => Profile(
    userId: json['user_id'] as String,
    timezone: json['timezone'] as String,
    displayName: json['display_name'] as String?,
    healthConsentAt: json['health_consent_at'] == null
        ? null
        : DateTime.parse(json['health_consent_at'] as String),
    coachConsentAt: json['coach_consent_at'] == null
        ? null
        : DateTime.parse(json['coach_consent_at'] as String),
    birthYear: (json['birth_year'] as num?)?.toInt(),
    sex: Sex.fromCode(json['sex']),
    heightCm: (json['height_cm'] as num?)?.toInt(),
    weightKg: (json['weight_kg'] as num?)?.toDouble(),
  );
  final String userId;
  final String timezone;
  final String? displayName;
  final DateTime? healthConsentAt, coachConsentAt;

  /// Optional; only used to estimate cardio fitness when Fitbit has no value.
  final int? birthYear;

  /// Optional; only used for cardio fitness: with [birthYear] they give the
  /// fuller estimate, and sex picks the norms its level comes from.
  final Sex? sex;
  final int? heightCm;
  final double? weightKg;

  BodyDetails get body =>
      BodyDetails(sex: sex, heightCm: heightCm, weightKg: weightKg);

  /// Coach consent that covers the current provider.
  bool get hasCoachConsent =>
      coachConsentAt != null && !coachConsentAt!.isBefore(coachConsentSince);
  bool get hasHealthConsent => healthConsentAt != null;
}

abstract class ProfileRepository {
  /// Reads the trigger-created row and updates only timezone, if needed.
  Future<Profile> fetchProfile(String userId);
  Future<void> grantHealthConsent(String userId);
  Future<void> grantCoachConsent(String userId);

  /// Sets or, with null, clears the optional birth year.
  Future<void> setBirthYear(String userId, int? year);

  /// Sets the optional sex, height and weight together; null clears one.
  Future<void> setBody(String userId, BodyDetails body);
}

/// Sex, height and weight as people enter them in Settings.
class BodyDetails {
  const BodyDetails({this.sex, this.heightCm, this.weightKg});
  final Sex? sex;
  final int? heightCm;
  final double? weightKg;

  bool get isEmpty => sex == null && heightCm == null && weightKg == null;
}

/// Heights and weights the database accepts.
const minHeightCm = 100, maxHeightCm = 250;
const minWeightKg = 25.0, maxWeightKg = 300.0;

/// Birth years the database accepts (people aged about 11 to 126).
const minBirthYear = 1900, maxBirthYear = 2015;

class SupabaseProfileRepository implements ProfileRepository {
  SupabaseProfileRepository(
    this._client, {
    Future<String> Function()? deviceTimezone,
  }) : _deviceTimezone = deviceTimezone ?? _localTimezone;
  final SupabaseClient _client;
  final Future<String> Function() _deviceTimezone;

  static Future<String> _localTimezone() async =>
      (await FlutterTimezone.getLocalTimezone()).identifier;

  @override
  Future<Profile> fetchProfile(String userId) async {
    final row = await _client
        .from('profiles')
        .select(
          'user_id,display_name,timezone,health_consent_at,coach_consent_at,'
          'birth_year,sex,height_cm,weight_kg',
        )
        .eq('user_id', userId)
        .single();
    final timezone = await _deviceTimezone();
    if (timezone.isNotEmpty && timezone != row['timezone']) {
      try {
        await _client
            .from('profiles')
            .update({'timezone': timezone})
            .eq('user_id', userId);
        row['timezone'] = timezone;
      } catch (_) {
        // Keep the stored timezone and allow onboarding to continue.
      }
    }
    return Profile.fromJson(row);
  }

  @override
  Future<void> grantHealthConsent(String userId) => _client
      .from('consent_events')
      .insert({'user_id': userId, 'kind': 'health_data', 'granted': true});

  @override
  Future<void> grantCoachConsent(String userId) => _client
      .from('consent_events')
      .insert({'user_id': userId, 'kind': 'ai_coach', 'granted': true});

  @override
  Future<void> setBirthYear(String userId, int? year) async {
    if (year != null && (year < minBirthYear || year > maxBirthYear)) {
      throw ArgumentError.value(year, 'year');
    }
    await _client
        .from('profiles')
        .update({'birth_year': year})
        .eq('user_id', userId);
  }

  @override
  Future<void> setBody(String userId, BodyDetails body) async {
    final height = body.heightCm, weight = body.weightKg;
    if (height != null && (height < minHeightCm || height > maxHeightCm)) {
      throw ArgumentError.value(height, 'heightCm');
    }
    if (weight != null && (weight < minWeightKg || weight > maxWeightKg)) {
      throw ArgumentError.value(weight, 'weightKg');
    }
    await _client
        .from('profiles')
        .update({
          'sex': body.sex?.name,
          'height_cm': height,
          'weight_kg': weight == null ? null : (weight * 10).round() / 10,
        })
        .eq('user_id', userId);
  }
}
