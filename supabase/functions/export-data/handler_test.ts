import { createClient } from "npm:@supabase/supabase-js@2";
import { handler } from "./handler.ts";
import { assert, assertEquals } from "../_shared/test_helpers.ts";
import { HttpError } from "../_shared/supabase.ts";

const userId = "00000000-0000-4000-8000-000000000001";
function request() {
  return new Request("https://example.test/export", { method: "POST" });
}
Deno.test("export projects identity and connection fields, scopes every table and paginates records", async () => {
  const queries: URL[] = [];
  const connection = {
    status: "active",
    connected_at: "2026-11-01",
    last_synced_at: "2026-11-13",
    scopes: ["scope"],
    refresh_token_secret_id: "private-vault-id",
    health_user_id: "private-health-id",
    token: "private-token",
  };
  const db = createClient("https://example.test", "test-key", {
    auth: { persistSession: false, autoRefreshToken: false },
    global: {
      fetch: (input) => {
        const url = new URL(String(input));
        queries.push(url);
        const table = url.pathname.split("/").at(-1);
        if (url.pathname.includes("/auth/")) {
          return Promise.resolve(
            Response.json({
              id: userId,
              email: "user@example.test",
              app_metadata: { private: "hidden" },
            }),
          );
        }
        if (table === "health_connections") return Promise.resolve(Response.json(connection));
        if (table === "profiles") {
          return Promise.resolve(Response.json({ user_id: userId, timezone: "UTC" }));
        }
        if (table === "workouts") {
          const offset = Number(url.searchParams.get("offset"));
          // Equal start times cross the page boundary; ids break the tie.
          return Promise.resolve(Response.json(
            Array.from({ length: offset === 0 ? 1000 : 1 }, (_, i) => ({
              id: String(offset + i).padStart(4, "0"),
              started_at: "2026-11-16T10:00:00Z",
            })),
          ));
        }
        if (table === "daily_metrics") {
          const offset = Number(url.searchParams.get("offset"));
          return Promise.resolve(Response.json(
            offset === 0
              ? Array.from({ length: 1000 }, (_, i) => ({ date: String(i) }))
              : [{ date: "last" }],
          ));
        }
        return Promise.resolve(Response.json([{ id: 1 }]));
      },
    },
  });
  const response = await handler(request(), {
    db,
    userId: () => Promise.resolve(userId),
    now: () => 0,
  });
  assertEquals(response.status, 200);
  const body = await response.json();
  assertEquals(body.exported_at, "1970-01-01T00:00:00.000Z");
  assertEquals(body.user, { id: userId, email: "user@example.test" });
  assertEquals(body.health_connection, {
    status: "active",
    connected_at: "2026-11-01",
    last_synced_at: "2026-11-13",
    scopes: ["scope"],
  });
  assertEquals(body.daily_metrics.length, 1001);
  assertEquals(body.workouts.length, 1001);
  assertEquals(body.workouts.at(-1), { id: "1000", started_at: "2026-11-16T10:00:00Z" });
  assertEquals(new Set(body.workouts.map((row: { id: string }) => row.id)).size, 1001);
  for (const value of ["private-vault-id", "private-health-id", "private-token", "app_metadata"]) {
    assert(!JSON.stringify(body).includes(value));
  }
  // Each table is filtered to this user by the column that names them.
  const scope: Record<string, string[]> = {
    friendships: ["user_a", "user_b"],
    friend_invites: ["inviter_id"],
    high_fives: ["from_user", "to_user"],
  };
  for (const url of queries.filter((url) => url.pathname.includes("/rest/"))) {
    const table = url.pathname.split("/").at(-1)!;
    const columns = (scope[table] ?? ["user_id"]).filter((column) =>
      url.searchParams.get(column) === "eq." + userId
    );
    assertEquals([table, columns.length], [table, 1]);
  }
  for (const [table, columns] of Object.entries(scope)) {
    assertEquals(
      queries.filter((url) => url.pathname.endsWith(table))
        .map((url) => columns.find((column) => url.searchParams.has(column))),
      columns,
    );
  }
  assertEquals(
    queries.find((url) => url.pathname.endsWith("daily_metrics"))?.searchParams.get("order"),
    "date.asc",
  );
  assertEquals(
    queries.find((url) => url.pathname.endsWith("coach_messages"))?.searchParams.get("order"),
    "id.asc",
  );
  assertEquals(
    queries.find((url) => url.pathname.endsWith("consent_events"))?.searchParams.get("order"),
    "id.asc",
  );
  // The game layer is part of the export too.
  assertEquals(body.daily_rings, [{ id: 1 }]);
  assertEquals(body.streaks, [{ id: 1 }]);
  assertEquals(body.character, { id: 1 });
  // Friendships from both sides, invites, and high-fives sent and received.
  assertEquals(body.friendships, [{ id: 1 }, { id: 1 }]);
  assertEquals(body.friend_invites, [{ id: 1 }]);
  assertEquals([body.high_fives_sent, body.high_fives_received], [[{ id: 1 }], [{ id: 1 }]]);
  // Challenges: the user's memberships, each with its challenge embedded.
  assertEquals(body.challenges, [{ id: 1 }]);
  const members = queries.find((url) => url.pathname.endsWith("challenge_members"))!;
  assertEquals(members.searchParams.get("select"), "*,challenge:challenges(*)");
  assertEquals(members.searchParams.get("order"), "joined_at.asc,challenge_id.asc");
  assertEquals(
    queries.find((url) => url.pathname.endsWith("point_events"))?.searchParams.get("order"),
    "date.asc,id.asc",
  );
  // Fitness tests the user entered, oldest first.
  assertEquals(body.fitness_tests, [{ id: 1 }]);
  assertEquals(
    queries.find((url) => url.pathname.endsWith("fitness_tests"))?.searchParams.get("order"),
    "tested_on.asc,id.asc",
  );
  const workoutQueries = queries.filter((url) => url.pathname.endsWith("workouts"));
  assertEquals(workoutQueries.map((url) => url.searchParams.get("order")), [
    "started_at.asc,id.asc",
    "started_at.asc,id.asc",
  ]);
  assertEquals(
    workoutQueries.map((url) => url.searchParams.get("offset")),
    ["0", "1000"],
  );
});

Deno.test("export returns null for an absent connection and requires a session", async () => {
  const db = createClient("https://example.test", "test-key", {
    auth: { persistSession: false, autoRefreshToken: false },
    global: {
      fetch: (input) =>
        Promise.resolve(Response.json(String(input).includes("/auth/") ? { id: userId } : [])),
    },
  });
  const response = await handler(request(), { db, userId: () => Promise.resolve(userId) });
  assertEquals(response.status, 200);
  const body = await response.json();
  assertEquals(body.health_connection, null);
  assertEquals(body.workouts, []);
  assertEquals([body.character, body.daily_rings, body.point_events], [null, [], []]);
  assertEquals([body.friendships, body.high_fives_sent, body.challenges], [[], [], []]);
  assertEquals(body.fitness_tests, []);
  assertEquals(
    (await handler(request(), { userId: () => Promise.reject(new HttpError(401, "unauthorized")) }))
      .status,
    401,
  );
});
