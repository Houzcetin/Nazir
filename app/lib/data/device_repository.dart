import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'providers.dart';

enum BatteryStatus { high, medium, low, empty }

/// A paired tracker from Google Health (public.paired_devices).
class PairedDevice {
  const PairedDevice({
    required this.name,
    this.version,
    this.batteryLevel,
    this.batteryStatus,
    this.lastSyncTime,
  });

  factory PairedDevice.fromJson(Map<String, dynamic> json) {
    final level = json['battery_level'];
    final status = json['battery_status'];
    final synced = json['last_sync_time'];
    return PairedDevice(
      name: json['device_name'] as String,
      version: json['device_version'] as String?,
      batteryLevel: level is num ? level.round().clamp(0, 100) : null,
      batteryStatus: switch (status) {
        'High' => BatteryStatus.high,
        'Medium' => BatteryStatus.medium,
        'Low' => BatteryStatus.low,
        'Empty' => BatteryStatus.empty,
        _ => null,
      },
      lastSyncTime: synced is String ? DateTime.tryParse(synced) : null,
    );
  }

  final String name;
  final String? version;
  final int? batteryLevel;
  final BatteryStatus? batteryStatus;
  final DateTime? lastSyncTime;

  /// Shown name: the model from Google Health, or a generic one.
  String get displayName =>
      (version?.trim().isNotEmpty ?? false) ? version!.trim() : 'Fitbit tracker';

  /// Battery as 0–100 for the bar. Falls back to the status when Google
  /// only reports High, Medium, Low or Empty. Null when neither is known.
  int? get batteryFill =>
      batteryLevel ??
      switch (batteryStatus) {
        BatteryStatus.high => 100,
        BatteryStatus.medium => 60,
        BatteryStatus.low => 25,
        BatteryStatus.empty => 5,
        null => null,
      };
}

abstract class DeviceRepository {
  Future<List<PairedDevice>> fetchDevices(String userId);
}

class SupabaseDeviceRepository implements DeviceRepository {
  SupabaseDeviceRepository(this._client);
  final SupabaseClient _client;

  @override
  Future<List<PairedDevice>> fetchDevices(String userId) async {
    final rows = await _client
        .from('paired_devices')
        .select(
          'device_name,device_version,battery_level,battery_status,last_sync_time',
        )
        .eq('user_id', userId);
    return [
      for (final row in rows) PairedDevice.fromJson(Map<String, dynamic>.from(row)),
    ];
  }
}

class NoDeviceRepository implements DeviceRepository {
  const NoDeviceRepository();
  @override
  Future<List<PairedDevice>> fetchDevices(String userId) async => const [];
}

/// Demo mode: a tracker that synced a few minutes ago.
class DemoDeviceRepository implements DeviceRepository {
  DemoDeviceRepository([DateTime Function()? clock]) : _clock = clock ?? DateTime.now;
  final DateTime Function() _clock;

  @override
  Future<List<PairedDevice>> fetchDevices(String userId) async => [
    PairedDevice(
      name: 'demo-air',
      version: 'Fitbit Air',
      batteryLevel: 72,
      batteryStatus: BatteryStatus.high,
      lastSyncTime: _clock().subtract(const Duration(minutes: 12)),
    ),
  ];
}

final deviceRepositoryProvider = Provider<DeviceRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  return client == null ? const NoDeviceRepository() : SupabaseDeviceRepository(client);
});

/// The most recently synced tracker of an active connection, or null.
/// Refreshes with [connectionProvider] (pull to refresh, Sync now, Settings).
final pairedDeviceProvider = FutureProvider<PairedDevice?>((ref) async {
  final userId = ref.watch(currentUserProvider.select((user) => user?.id));
  if (!ref.watch(backendConfiguredProvider) || userId == null) return null;
  final connection = await ref.watch(connectionProvider.future);
  if (connection == null || !connection.isActive) return null;
  final devices = await ref.watch(deviceRepositoryProvider).fetchDevices(userId);
  if (devices.isEmpty) return null;
  final sorted = [...devices]..sort((a, b) {
      final at = a.lastSyncTime, bt = b.lastSyncTime;
      if (at == null) return bt == null ? 0 : 1;
      if (bt == null) return -1;
      return bt.compareTo(at);
    });
  return sorted.first;
});
