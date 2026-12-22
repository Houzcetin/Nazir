import { record } from "./google.ts";

/** Scope for users.pairedDevices (battery level and last sync of the tracker). */
export const DEVICE_SCOPE = "https://www.googleapis.com/auth/googlehealth.settings.readonly";

export const BATTERY_STATUSES = ["High", "Medium", "Low", "Empty"] as const;
export type BatteryStatus = typeof BATTERY_STATUSES[number];

/** A row of public.paired_devices without user_id and updated_at. */
export interface PairedDevice {
  device_name: string;
  device_type: string;
  device_version: string | null;
  battery_level: number | null;
  battery_status: BatteryStatus | null;
  last_sync_time: string | null;
}

const MAX_DEVICES = 5;

function text(value: unknown, max: number): string | null {
  if (typeof value !== "string") return null;
  const trimmed = value.trim();
  return trimmed ? trimmed.slice(0, max) : null;
}

/**
 * Maps a users.pairedDevices list response to rows. Keeps trackers only.
 * UNVERIFIED: field names follow the Google Health API v4 PairedDevice reference
 * (deviceType, batteryLevel, batteryStatus, lastSyncTime, deviceVersion); confirm
 * that a Fitbit Air is listed and that batteryLevel is a percentage on a real account.
 */
export function mapPairedDevices(body: unknown): PairedDevice[] {
  const list = record(body).pairedDevices;
  if (!Array.isArray(list)) return [];
  const devices: PairedDevice[] = [];
  const seen = new Set<string>();
  for (const item of list) {
    const device = record(item);
    const name = text(device.name, 200);
    if (!name || seen.has(name)) continue;
    const type = text(device.deviceType, 40);
    // Trackers (Fitbit Air, Charge) and watches (Pixel Watch, Sense); not scales or phones.
    if (!type || !/TRACKER|WATCH/.test(type.toUpperCase())) continue;
    const level = device.batteryLevel;
    const status = device.batteryStatus;
    const synced = text(device.lastSyncTime, 64);
    seen.add(name);
    devices.push({
      device_name: name,
      device_type: type,
      device_version: text(device.deviceVersion, 60),
      battery_level: typeof level === "number" && Number.isFinite(level)
        ? Math.min(100, Math.max(0, Math.round(level)))
        : null,
      battery_status: BATTERY_STATUSES.includes(status as BatteryStatus)
        ? status as BatteryStatus
        : null,
      last_sync_time: synced && !Number.isNaN(Date.parse(synced))
        ? new Date(synced).toISOString()
        : null,
    });
    if (devices.length === MAX_DEVICES) break;
  }
  return devices;
}

/**
 * The shape of a pairedDevices response for logs: top-level keys, then each item's
 * deviceType and field names. No names, ids or values that identify a person.
 */
export function describePairedDevices(body: unknown): string {
  const top = record(body);
  const list = top.pairedDevices;
  const keys = Object.keys(top).slice(0, 10).join(",");
  if (!Array.isArray(list)) return `keys=[${keys}] no pairedDevices list`;
  const items = list.slice(0, MAX_DEVICES).map((item) => {
    const device = record(item);
    const type = typeof device.deviceType === "string" ? device.deviceType.slice(0, 40) : typeof device.deviceType;
    return `${type}{${Object.keys(device).slice(0, 15).join(",")}}`;
  });
  return `keys=[${keys}] items=${list.length} ${items.join(" ")}`;
}
