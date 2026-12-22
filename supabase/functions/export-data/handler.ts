import type { SupabaseClient } from "npm:@supabase/supabase-js@2";
import {
  createServiceClient,
  errorResponse,
  HttpError,
  jsonResponse,
  preflightOrMethod,
  requireUserId,
} from "../_shared/supabase.ts";

interface Dependencies {
  db?: SupabaseClient;
  userId?: typeof requireUserId;
  now?: () => number;
}
function check(error: unknown): void {
  if (error) throw new HttpError(500, "export_failed");
}

export async function handler(req: Request, deps: Dependencies = {}): Promise<Response> {
  const early = preflightOrMethod(req);
  if (early) return early;
  try {
    const userId = await (deps.userId ?? requireUserId)(req);
    const db = deps.db ?? createServiceClient();
    // Every query is scoped to the user: by user_id, or by the column that names them.
    const rows = async (
      table: string,
      order: string,
      secondaryOrder?: string,
      column = "user_id",
      select = "*",
    ) => {
      const all: Record<string, unknown>[] = [];
      for (let offset = 0;; offset += 1000) {
        let query = db.from(table).select(select).eq(column, userId).order(order);
        if (secondaryOrder) query = query.order(secondaryOrder);
        const result = await query.range(offset, offset + 999);
        check(result.error);
        // A select chosen at run time is untyped, so the rows are cast like "*" rows.
        const page = (result.data ?? []) as unknown as Record<string, unknown>[];
        all.push(...page);
        if (page.length < 1000) return all;
      }
    };
    const [
      user,
      profile,
      connection,
      consent,
      metrics,
      messages,
      workouts,
      devices,
      character,
      rings,
      points,
      streaks,
      friendsAsA,
      friendsAsB,
      invites,
      highFivesSent,
      highFivesReceived,
      challenges,
      fitnessTests,
    ] = await Promise
      .all([
        db.auth.admin.getUserById(userId),
        db.from("profiles").select("*").eq("user_id", userId).maybeSingle(),
        db.from("health_connections").select("status,connected_at,last_synced_at,scopes")
          .eq("user_id", userId).maybeSingle(),
        rows("consent_events", "id"),
        rows("daily_metrics", "date"),
        rows("coach_messages", "id"),
        rows("workouts", "started_at", "id"),
        rows("paired_devices", "device_name"),
        db.from("characters").select("*").eq("user_id", userId).maybeSingle(),
        rows("daily_rings", "date"),
        rows("point_events", "date", "id"),
        rows("streaks", "kind"),
        rows("friendships", "created_at", "user_b", "user_a"),
        rows("friendships", "created_at", "user_a", "user_b"),
        rows("friend_invites", "created_at", "code", "inviter_id"),
        rows("high_fives", "date", "to_user", "from_user"),
        rows("high_fives", "date", "from_user", "to_user"),
        // The user's own place in each challenge, with the challenge itself.
        rows(
          "challenge_members",
          "joined_at",
          "challenge_id",
          "user_id",
          "*, challenge:challenges(*)",
        ),
        rows("fitness_tests", "tested_on", "id"),
      ]);
    check(user.error);
    check(profile.error);
    check(connection.error);
    check(character.error);
    if (!user.data.user) throw new HttpError(401, "unauthorized");
    const health = connection.data;
    return jsonResponse({
      exported_at: new Date((deps.now ?? Date.now)()).toISOString(),
      user: { id: user.data.user.id, email: user.data.user.email ?? null },
      profile: profile.data,
      consent_events: consent,
      health_connection: health
        ? {
          status: health.status,
          connected_at: health.connected_at,
          last_synced_at: health.last_synced_at,
          scopes: health.scopes,
        }
        : null,
      daily_metrics: metrics,
      coach_messages: messages,
      workouts,
      paired_devices: devices,
      character: character.data,
      daily_rings: rings,
      point_events: points,
      streaks,
      friendships: [...friendsAsA, ...friendsAsB],
      friend_invites: invites,
      high_fives_sent: highFivesSent,
      high_fives_received: highFivesReceived,
      challenges,
      fitness_tests: fitnessTests,
    });
  } catch (error) {
    return errorResponse(error);
  }
}
