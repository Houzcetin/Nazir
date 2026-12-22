import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wearable_companion/core/theme.dart';
import 'package:wearable_companion/data/auth_repository.dart';
import 'package:wearable_companion/data/device_repository.dart';
import 'package:wearable_companion/data/health_repository.dart';
import 'package:wearable_companion/data/providers.dart';
import 'package:wearable_companion/features/devices/device_battery_bar.dart';

final now = DateTime.utc(2026, 12, 2, 10);

PairedDevice air({int? level = 72, BatteryStatus? status = BatteryStatus.high,
    Duration ago = const Duration(minutes: 12)}) => PairedDevice(
  name: 'users/me/pairedDevices/air',
  version: 'Fitbit Air',
  batteryLevel: level,
  batteryStatus: status,
  lastSyncTime: now.subtract(ago),
);

class FakeDevices implements DeviceRepository {
  FakeDevices(this.devices);
  final List<PairedDevice> devices;
  int fetches = 0;
  @override
  Future<List<PairedDevice>> fetchDevices(String userId) async {
    fetches++;
    return devices;
  }
}

void main() {
  Future<void> pump(WidgetTester tester, Widget bar, PairedDevice? device) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [pairedDeviceProvider.overrideWith((ref) async => device)],
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(body: Padding(padding: const EdgeInsets.all(16), child: bar)),
      ),
    ));
    await tester.pumpAndSettle();
  }

  BatteryCells bar(WidgetTester tester) =>
      tester.widget(find.byKey(const Key('device-battery-bar')));

  testWidgets('Today pill shows the battery and speaks the full status', (tester) async {
    await pump(tester, DeviceBatteryBar.compact(now: () => now), air());
    expect(find.byKey(const Key('device-battery-pill')), findsOneWidget);
    expect(find.text('72%'), findsOneWidget);
    expect(find.byIcon(Icons.watch_outlined), findsOneWidget);
    expect(find.byKey(const Key('device-battery-bar')), findsNothing);
    expect(
      find.bySemanticsLabel('Fitbit Air battery 72 percent, synced 12 minutes ago'),
      findsOneWidget,
    );
  });

  testWidgets('a low battery turns the pill red', (tester) async {
    await pump(tester, DeviceBatteryBar.compact(now: () => now), air(level: 12));
    final text = tester.widget<Text>(find.byKey(const Key('device-battery-percent')));
    final scheme = Theme.of(tester.element(find.text('12%'))).colorScheme;
    expect(text.style?.color, scheme.error);
  });

  testWidgets('status-only devices fill the bar from the status', (tester) async {
    await pump(
      tester,
      DeviceBatteryBar.detail(now: () => now),
      air(level: null, status: BatteryStatus.medium, ago: const Duration(hours: 3)),
    );
    expect(find.text('Medium'), findsOneWidget);
    expect(find.textContaining('Synced 3 h ago'), findsOneWidget);
    expect(bar(tester).fill, 60);
    expect(bar(tester).lit, 6);
    expect(find.text('Fitbit Air'), findsOneWidget);
  });

  testWidgets('Today hides the pill without a device; Settings explains why', (tester) async {
    await pump(tester, const DeviceBatteryBar.compact(), null);
    expect(find.byKey(const Key('device-battery-pill')), findsNothing);
    expect(find.byKey(const Key('device-battery-empty')), findsNothing);

    await pump(tester, const DeviceBatteryBar.detail(), null);
    expect(find.text(DeviceBatteryBar.noDeviceText), findsOneWidget);
  });

  testWidgets('Settings detail adds the exact sync time', (tester) async {
    await pump(tester, DeviceBatteryBar.detail(now: () => now), air(level: 15));
    expect(find.text('15%'), findsOneWidget);
    expect(find.textContaining('Synced 12 min ago · '), findsOneWidget);
    final scheme = Theme.of(tester.element(find.byKey(const Key('device-battery-bar'))))
        .colorScheme;
    expect(bar(tester).color, scheme.error);
  });

  test('bar colours follow the battery thresholds', () {
    final scheme = buildTheme(Brightness.light).colorScheme;
    expect(batteryColor(100, scheme), AppColors.activity);
    expect(batteryColor(50, scheme), AppColors.activity);
    expect(batteryColor(49, scheme), AppColors.points);
    expect(batteryColor(20, scheme), AppColors.points);
    expect(batteryColor(19, scheme), scheme.error);
  });

  test('synced-ago text', () {
    expect(syncedAgo(null, now), 'Last sync unknown');
    expect(syncedAgo(now, now), 'Synced just now');
    expect(syncedAgo(now.subtract(const Duration(days: 1)), now), 'Synced 1 day ago');
    expect(syncedAgo(now.subtract(const Duration(days: 3)), now), 'Synced 3 days ago');
  });

  test('rows map safely from the database', () {
    final device = PairedDevice.fromJson({
      'device_name': 'n',
      'device_version': null,
      'battery_level': 130,
      'battery_status': 'Full',
      'last_sync_time': 'not a date',
    });
    expect(device.displayName, 'Fitbit tracker');
    expect(device.batteryLevel, 100);
    expect(device.batteryStatus, isNull);
    expect(device.lastSyncTime, isNull);
    expect(const PairedDevice(name: 'x').batteryFill, isNull);
  });

  group('pairedDeviceProvider', () {
    ProviderContainer container(FakeDevices devices, {bool active = true}) {
      final c = ProviderContainer(overrides: [
        backendConfiguredProvider.overrideWithValue(true),
        currentUserProvider.overrideWithValue(const AppUser(id: 'user-1')),
        connectionProvider.overrideWith((ref) async => HealthConnection(
          status: active ? ConnectionStatus.active : ConnectionStatus.revoked,
        )),
        deviceRepositoryProvider.overrideWithValue(devices),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    test('picks the most recently synced tracker', () async {
      final older = PairedDevice(name: 'old', lastSyncTime: now.subtract(const Duration(days: 2)));
      final unknown = const PairedDevice(name: 'unknown');
      final c = container(FakeDevices([older, unknown, air()]));
      expect((await c.read(pairedDeviceProvider.future))?.name, air().name);
    });

    test('is empty without an active connection', () async {
      final devices = FakeDevices([air()]);
      final c = container(devices, active: false);
      expect(await c.read(pairedDeviceProvider.future), isNull);
      expect(devices.fetches, 0);
    });
  });
}
