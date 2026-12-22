import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/theme.dart';
import '../../data/device_repository.dart';

/// Battery of the paired Fitbit, like the Google Health app shows it.
/// [DeviceBatteryBar.compact] is a pill in the Today header and hides itself
/// when there is no device; [DeviceBatteryBar.detail] goes in the Settings
/// Google Health card and explains how to make the battery appear.
class DeviceBatteryBar extends ConsumerWidget {
  const DeviceBatteryBar.compact({super.key, this.now}) : detail = false;
  const DeviceBatteryBar.detail({super.key, this.now}) : detail = true;

  final bool detail;

  /// Clock for "Synced 12 min ago"; tests pass a fixed time.
  final DateTime Function()? now;

  static const noDeviceText =
      'Battery shows after the next sync. If it does not appear, reconnect '
      'Google Health with Manage connection to allow device info.';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final device = ref.watch(pairedDeviceProvider).value;
    if (device == null) {
      if (!detail || ref.watch(pairedDeviceProvider).isLoading) {
        return const SizedBox.shrink();
      }
      return Padding(
        padding: const EdgeInsets.only(top: AppSpace.l),
        child: Text(
          noDeviceText,
          key: const Key('device-battery-empty'),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    final at = (now ?? DateTime.now)();
    if (!detail) return _BatteryPill(device: device, now: at);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.l),
      child: _BatteryContent(device: device, detail: true, now: at),
    );
  }
}

/// Spoken summary, e.g. "Fitbit Air battery 72 percent, synced 12 minutes ago".
String batteryLabel(PairedDevice device, DateTime now) {
  final level = device.batteryLevel;
  final spoken = level != null
      ? '$level percent'
      : (device.batteryStatus?.name ?? 'unknown');
  final ago = device.lastSyncTime == null
      ? 'last sync unknown'
      : syncedAgo(device.lastSyncTime, now)
          .replaceFirst('Synced', 'synced')
          .replaceFirst(' min ', ' minutes ');
  return '${device.displayName} battery $spoken, $ago';
}

String batteryText(PairedDevice device) => device.batteryLevel != null
    ? '${device.batteryLevel}%'
    : switch (device.batteryStatus) {
        BatteryStatus.high => 'High',
        BatteryStatus.medium => 'Medium',
        BatteryStatus.low => 'Low',
        BatteryStatus.empty => 'Empty',
        null => '—',
      };

/// The Today header pill: tracker icon, five battery cells and the level.
/// Tapping it opens Settings, where the detail lives.
class _BatteryPill extends StatelessWidget {
  const _BatteryPill({required this.device, required this.now});
  final PairedDevice device;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fill = device.batteryFill;
    final low = fill != null && fill < 20;
    final ink = low ? scheme.error : scheme.onSurface;
    return Semantics(
      button: true,
      label: batteryLabel(device, now),
      excludeSemantics: true,
      child: Material(
        key: const Key('device-battery-pill'),
        color: low ? scheme.error.withValues(alpha: 0.14) : scheme.surfaceContainerLowest,
        shape: StadiumBorder(
          side: low ? BorderSide.none : BorderSide(color: scheme.outline, width: 1.5),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: () => GoRouter.maybeOf(context)?.go('/settings'),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.watch_outlined, size: 18, color: ink),
                const SizedBox(width: 6),
                BatteryCells(fill: fill, color: fill == null ? scheme.outline : batteryColor(fill, scheme)),
                const SizedBox(width: 7),
                Text(
                  batteryText(device),
                  key: const Key('device-battery-percent'),
                  style: AppType.mono(size: 14, color: ink, weight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A battery as a row of cells, lit up to [fill] percent.
class BatteryCells extends StatelessWidget {
  const BatteryCells({
    super.key,
    required this.fill,
    required this.color,
    this.count = 5,
    this.cellWidth = 4,
    this.height = 12,
    this.gap = 2,
  });

  final int? fill;
  final Color color;
  final int count;

  /// Null stretches the cells across the available width.
  final double? cellWidth;
  final double height, gap;

  /// How many cells are lit: any charge lights at least one.
  int get lit => fill == null || fill! <= 0 ? 0 : ((fill! / 100) * count).ceil().clamp(1, count);

  @override
  Widget build(BuildContext context) {
    final empty = Theme.of(context).colorScheme.surfaceContainerHighest;
    Widget cell(int i) => Container(
      width: cellWidth,
      height: height,
      decoration: BoxDecoration(
        color: i < lit ? color : empty,
        borderRadius: BorderRadius.circular(1.5),
      ),
    );
    return ExcludeSemantics(
      child: Row(
        mainAxisSize: cellWidth == null ? MainAxisSize.max : MainAxisSize.min,
        children: [
          for (var i = 0; i < count; i++) ...[
            if (i > 0) SizedBox(width: gap),
            cellWidth == null ? Expanded(child: cell(i)) : cell(i),
          ],
        ],
      ),
    );
  }
}

/// Bar colour: green at 50% and above, gold from 20%, the error colour below.
Color batteryColor(int fill, ColorScheme scheme) {
  if (fill >= 50) {
    return scheme.brightness == Brightness.dark ? MetricColors.dark.activity : AppColors.activity;
  }
  if (fill >= 20) return AppColors.points;
  return scheme.error;
}

String syncedAgo(DateTime? time, DateTime now) {
  if (time == null) return 'Last sync unknown';
  final minutes = now.difference(time).inMinutes;
  if (minutes < 1) return 'Synced just now';
  if (minutes < 60) return 'Synced $minutes min ago';
  final hours = minutes ~/ 60;
  if (hours < 24) return 'Synced $hours h ago';
  final days = hours ~/ 24;
  return 'Synced $days ${days == 1 ? 'day' : 'days'} ago';
}

class _BatteryContent extends StatelessWidget {
  const _BatteryContent({
    required this.device,
    required this.detail,
    required this.now,
  });

  final PairedDevice device;
  final bool detail;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fill = device.batteryFill;
    final color = fill == null ? scheme.outline : batteryColor(fill, scheme);
    final percent = batteryText(device);
    final ago = syncedAgo(device.lastSyncTime, now);
    return Semantics(
      container: true,
      label: batteryLabel(device, now),
      child: ExcludeSemantics(
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(
                _batteryIcon(fill),
                key: const Key('device-battery-icon'),
                size: 20,
                color: color,
              ),
            ),
            const SizedBox(width: AppSpace.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    device.displayName,
                    style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600, fontSize: 15),
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),
                  BatteryCells(
                    key: const Key('device-battery-bar'),
                    fill: fill,
                    color: color,
                    count: 10,
                    cellWidth: null,
                    height: 8,
                    gap: 3,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    detail && device.lastSyncTime != null
                        ? '$ago · ${DateFormat('MMM d, h:mm a', 'en_US').format(device.lastSyncTime!.toLocal())}'
                        : ago,
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpace.m),
            Text(
              percent,
              key: const Key('device-battery-percent'),
              style: fill == null
                  ? theme.textTheme.titleMedium
                  : AppType.number(32, color: fill < 20 ? scheme.error : scheme.onSurface),
            ),
          ],
        ),
      ),
    );
  }

  static IconData _batteryIcon(int? fill) {
    if (fill == null) return Icons.battery_unknown_outlined;
    if (fill >= 90) return Icons.battery_full;
    if (fill >= 50) return Icons.battery_5_bar;
    if (fill >= 20) return Icons.battery_3_bar;
    return Icons.battery_alert;
  }
}
