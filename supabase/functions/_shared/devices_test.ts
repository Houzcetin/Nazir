import { describePairedDevices, DEVICE_SCOPE, mapPairedDevices } from "./devices.ts";
import { GOOGLE_SCOPES } from "./google.ts";
import { assertEquals } from "./test_helpers.ts";

Deno.test("paired devices keep trackers and map battery and last sync", () => {
  const rows = mapPairedDevices({
    pairedDevices: [
      {
        name: "users/me/pairedDevices/air",
        deviceType: "TRACKER",
        deviceVersion: "  Fitbit Air  ",
        batteryLevel: 72.4,
        batteryStatus: "High",
        lastSyncTime: "2026-12-02T09:15:00+03:00",
      },
      { name: "users/me/pairedDevices/scale", deviceType: "SCALE", batteryLevel: 40 },
    ],
  });
  assertEquals(rows, [{
    device_name: "users/me/pairedDevices/air",
    device_type: "TRACKER",
    device_version: "Fitbit Air",
    battery_level: 72,
    battery_status: "High",
    last_sync_time: "2026-12-02T06:15:00.000Z",
  }]);
});

Deno.test("paired devices drop invalid fields instead of storing them", () => {
  const [row] = mapPairedDevices({
    pairedDevices: [{
      name: "users/me/pairedDevices/a",
      deviceType: "TRACKER",
      batteryLevel: 140,
      batteryStatus: "Full",
      lastSyncTime: "yesterday",
      deviceVersion: "x".repeat(80),
    }],
  });
  assertEquals(row.battery_level, 100);
  assertEquals(row.battery_status, null);
  assertEquals(row.last_sync_time, null);
  assertEquals(row.device_version?.length, 60);
  assertEquals(mapPairedDevices({ pairedDevices: [{ deviceType: "TRACKER" }] }), []);
  assertEquals(
    mapPairedDevices({
      pairedDevices: [{ name: "n", deviceType: "TRACKER", batteryLevel: "9" }],
    })[0]
      .battery_level,
    null,
  );
});

Deno.test("paired devices ignore malformed bodies, duplicates and cap the list", () => {
  assertEquals(mapPairedDevices(null), []);
  assertEquals(mapPairedDevices({ pairedDevices: "no" }), []);
  const many = Array.from({ length: 8 }, (_, i) => ({ name: `d${i % 7}`, deviceType: "TRACKER" }));
  assertEquals(mapPairedDevices({ pairedDevices: many }).map((row) => row.device_name), [
    "d0",
    "d1",
    "d2",
    "d3",
    "d4",
  ]);
});

Deno.test("the connect flow requests the paired-devices scope", () => {
  assertEquals(GOOGLE_SCOPES.includes(DEVICE_SCOPE), true);
});

Deno.test("paired devices keep watches too, and describe a response without names", () => {
  const body = {
    pairedDevices: [
      { name: "users/me/pairedDevices/w", deviceType: "SMART_WATCH", batteryLevel: 30 },
      { name: "users/me/pairedDevices/s", deviceType: "SCALE", batteryLevel: 90 },
    ],
    nextPageToken: "",
  };
  assertEquals(mapPairedDevices(body).map((d) => d.battery_level), [30]);
  const shape = describePairedDevices(body);
  assertEquals(shape, "keys=[pairedDevices,nextPageToken] items=2 SMART_WATCH{name,deviceType,batteryLevel} SCALE{name,deviceType,batteryLevel}");
  assertEquals(shape.includes("users/me"), false);
  assertEquals(describePairedDevices({ devices: [] }), "keys=[devices] no pairedDevices list");
});
