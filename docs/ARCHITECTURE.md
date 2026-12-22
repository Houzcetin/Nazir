# Wearable Health Companion: Architecture

## Context
We're building a better companion app for Google's $99 Fitbit Air (launched May 2026). It pulls sleep, heart rate and activity through the official **Google Health API (v4)**, shows a one-screen daily summary with weekly and monthly trends, and adds an AI coach (Claude) that explains trends in plain language. The legacy Fitbit Web API was turned off on Nov 2, 2026, so Google Health API v4 is the only option.

**Team and cadence:** two developers, with a progress demo every week. **Platforms:** Android and iOS. Planning and stage status are in [PLAN.md](PLAN.md); the full report is [TECHNICAL_REPORT.md](TECHNICAL_REPORT.md).

**Demo Day targets:** (a) a real Fitbit Air syncing live, (b) 5 users compare our morning summary with the official app, (c) "Why did I sleep badly this week?" answered with the numbers behind it.

---

## 1. Facts from the Google Health API that shape the design
- Base URL: `https://health.googleapis.com/v4`. Auth is Google OAuth 2.0 with scopes `https://www.googleapis.com/auth/googlehealth.{scope}`.
- **Scopes we need (read-only):** `sleep.readonly`, `activity_and_fitness.readonly`, `health_metrics_and_measurements.readonly`, `profile.readonly`.
- **Data types for the MVP:** `sleep`, `daily-resting-heart-rate`, `daily-heart-rate-variability`, `steps`, `active-zone-minutes`, `activity-level` (gives active minutes), `total-calories`, `daily-oxygen-saturation`. We skip intraday `heart-rate` for the MVP.
- **Read method:** `dataPoints:dailyRollUp` (with `windowSizeDays: 1` for one day) for steps, active-zone minutes and calories. Resting HR, HRV, SpO2 and activity level are already daily values and are read with `list` (they have no rollup; see API_NOTES.md). Because these are Google's own daily values, our morning numbers should match the official app, which is what Demo Day target (b) tests. We don't recompute them ourselves.
- **Webhooks:** one subscriber per GCP project with the `AUTOMATIC` policy. Notifications carry metadata only (`healthUserId`, `dataType`, intervals), so we fetch the data afterwards. Each one comes with an `Authorization` secret and an ECDSA P-256 signature (`GOOGLE-HEALTH-API-SIGNATURE`; public keyset on gstatic, rotated every 30 days). We must reply 204 quickly, and retries can deliver duplicates.
- **Restricted scopes:** an unverified app is capped at 100 users, which is fine for the demo. Full verification needs a CASA assessment and is out of scope. ⚠️ Google OAuth apps in "Testing" status get refresh tokens that expire after about 7 days. Before the 5-user test we must either publish the consent screen as "In production" (unverified, which shows a warning screen) or plan for weekly re-consent. Verify this in week 1.

## 2. System overview

```mermaid
flowchart LR
  subgraph Phone["Flutter app (iOS / Android)"]
    direction TB
    UI["features: today · trends · play · coach · settings · workouts<br/>(auth)"]
    Data["data layer: auth, profile, health, coach repositories<br/>(Riverpod providers)"]
    WK["workouts: detector · prompts · history review"]
    Q[("SharedPreferences<br/>pending workout queue")]
    LN["local notifications"]
    UI --> Data
    UI --> WK
    WK --> Q
    WK --> LN
  end
  subgraph Native["On-device sensors"]
    CM["iOS CoreMotion + pedometer<br/>BGAppRefreshTask (Swift)"]
    AR["Android activity recognition + pedometer"]
  end
  subgraph SB["Supabase (Frankfurt)"]
    direction TB
    PG[("Postgres + RLS<br/>21 tables")]
    V[("Vault<br/>refresh tokens, cron secrets")]
    CR["pg_cron + pg_net<br/>scheduled-sync, every 15 min"]
    EF["Edge Functions (Deno)<br/>health-oauth-start · health-oauth-callback<br/>health-webhook · sync-worker<br/>coach · export-data · delete-account"]
    CR --> EF
    EF --> PG
    EF --> V
  end
  G["Google Health API v4<br/>OAuth + webhooks"]
  A["Anthropic API<br/>(coach model)"]
  Data -- "JWT, RLS reads" --> PG
  Data -- "invoke" --> EF
  WK -- "insert workouts (RLS, consent)" --> PG
  Native --> WK
  EF <--> G
  EF --> A
```

The app reads its own rows straight from Postgres under RLS. It calls Edge Functions only for work that needs a secret or the service role: connecting Google Health, syncing, the coach, export and deletion. Workouts are the one feature the app writes itself, directly into `workouts` (RLS requires health consent).

**Two-step auth (decided):**
1. **Identity:** native Google Sign-In (`google_sign_in`), then `supabase.auth.signInWithIdToken`. This requests basic scopes only.
2. **Connect Google Health:** the app opens the `health-oauth-start` URL in a browser via `flutter_web_auth_2`. That function builds the Google consent URL with `access_type=offline`, `prompt=consent`, the health scopes, and `state` (a signed, ten-minute nonce tied to the Supabase user). `health-oauth-callback` exchanges the code, calls `users.getIdentity` to get the `healthUserId`, stores the refresh token in Vault through an RPC, queues a backfill (today plus the previous 35 local dates) and redirects to the app deep link `wearablecompanion://connected`.

All Edge Functions run with the gateway JWT check turned off (`supabase/config.toml`) and authenticate inside the handler: a user JWT, the exact service-role key, the cron secret, or Google's webhook secret and signature.

## 3. Data flows

### 3.1 Sync (manual, scheduled, webhook)

```mermaid
sequenceDiagram
  autonumber
  participant App as Flutter app
  participant DB as Postgres
  participant W as sync-worker
  participant H as health-webhook
  participant G as Google Health API
  participant C as pg_cron (15 min)
  App->>DB: "Sync now": request_sync(days_back 1) queues today and yesterday
  App->>W: invoke (user JWT)
  C->>DB: run_scheduled_sync(): queue 9 types × last 3 dates per active connection
  C->>W: pg_net POST with x-cron-secret
  G-->>H: webhook (secret + ECDSA signature, no health values)
  H->>DB: enqueue_webhook_job() (idempotent), reply 204
  W->>DB: claim_sync_jobs() (≤25 at once, ≤200 per call, ~38 s budget)
  W->>G: refresh token from Vault, then dailyRollUp / list per type
  W->>DB: merge sparse upsert into daily_metrics, mark job done, set last_synced_at
```

- `health-webhook` checks the Authorization secret and the signature, inserts into `sync_queue` (a unique index on user, data type and date while pending collapses duplicates) and returns 204. It does no heavy work and never invokes the worker.
- `scheduled-sync` calls `public.run_scheduled_sync()` every 15 minutes via pg_cron. It queues all nine data types for today and the previous two local dates of every active connection, then calls `sync-worker` through pg_net. Vault supplies `project_url` and `sync_cron_secret`; the matching function secret is `SYNC_CRON_SECRET`. Missing Vault configuration produces a notice after enqueuing.
- `sync-worker` accepts the constant-time cron secret, the service-role bearer, or a verified user JWT. Only cron/service calls claim the global queue through `claim_sync_jobs(batch_size)`; a user call uses the service-only overload `claim_sync_jobs(batch_size, p_user_id)` with the verified caller's ID and only touches that user's jobs. Before a user claim, the service-only `try_start_user_sync` RPC atomically allows one call per user per 60 seconds (`user_sync_rate_limits`); repeated or concurrent calls get HTTP 429 `sync_rate_limited`, which the app shows as "Sync already in progress. Try again in a minute." Users without health consent are skipped before their connection or Vault token is read. One call runs one bounded pass: it refreshes the access token, reads the affected dates, upserts aggregates, retries transient failures with a backoff of 30 s to 240 s (failing on attempt 5), and records `last_synced_at` only for users with no failure and no pending work. Details: [supabase/functions/README.md](../supabase/functions/README.md).
- First connection runs a 36-date backfill (calories need several requests because of the 14-day rollup limit), then the user taps **Sync now**.
- We store **daily aggregates only**. Raw intraday streams are never stored. Demo rows (`is_demo`) come from the service-only `seed_demo_metrics` RPC.

### 3.2 Coach

```mermaid
sequenceDiagram
  autonumber
  participant App as Coach screen
  participant C as coach function
  participant DB as Postgres
  participant M as Anthropic API
  App->>C: question (1–500 chars) + thread id, user JWT
  C->>DB: check coach consent and the 24-hour question count
  C->>DB: load last 6 thread messages
  loop at most 6 model calls
    C->>M: prompt, history, tools
    M-->>C: tool_use (get_daily_metrics / compare_periods)
    C->>DB: read the caller's aggregates only
    C->>M: tool_result
  end
  M-->>C: final answer
  C->>DB: store question, answer and exact tool results (facts_json)
  C-->>App: {threadId, answer, facts, isDemo}
  App->>App: render answer, "Numbers used" shows facts
```

- `coach` verifies the session, checks `coach_consent_at` and enforces a rolling 24-hour limit with `coach_messages_today` (default 30, `COACH_DAILY_LIMIT` overrides). Accepted questions count even when the model call fails.
- The official Anthropic SDK calls `COACH_MODEL` (the code default is `claude-opus-5-5`; changing it is a one-line setting) with medium effort and the server-side fallback beta. The manual loop makes at most six calls and preserves every assistant block unchanged.
- The deterministic `get_daily_metrics` and `compare_periods` tools read only the user's aggregates. Ranges are inclusive and at most 92 days. Comparisons drop missing values, need four observations per period and rank the contributing dates. Averages and medians come only from tools, never from the model.
- The stable wellness-only prompt requires dates, numbers and missing-data and demo disclosure, and forbids diagnosis, treatment advice and causal claims. Today, the timezone and demo context go in the first user message.
- Questions and answers are stored in `coach_messages`; assistant `facts_json` holds the exact tool results the app shows as **Numbers used**.
- Measured quality: [COACH_EVAL.md](COACH_EVAL.md).

### 3.3 Workout detection

```mermaid
stateDiagram-v2
  [*] --> idle
  idle --> candidate: phone reports walking / running / cycling (confidence ≥ 75)
  candidate --> promptingStart: activity lasts walk 10 / run 3 / bike 5 min
  candidate --> idle: activity stops (gaps over 60 s)
  promptingStart --> active: Start (activity time since onset is included)
  promptingStart --> idle: Not now or 2 min timeout (30 min cooldown)
  active --> promptingStop: no movement for 5 min
  promptingStop --> active: Keep going or movement resumes
  promptingStop --> finished: Finish workout or 2 min timeout (ends at last movement)
  active --> finished: Stop (ends now)
  finished --> candidate: new activity after the 30 min cooldown
```

```mermaid
flowchart LR
  S["ActivitySource + StepSource<br/>(phone sensors or simulator)"] --> D["AutoWorkoutDetector<br/>(pure Dart, tick-driven)"]
  D --> N["WorkoutNotifier (Riverpod)"]
  N --> P{"app resumed?"}
  P -- yes --> Sheet["start / stop sheets<br/>Today card, summary"]
  P -- no --> LNo["local notification<br/>4 actions"]
  LNo --> N
  Sheet --> N
  N -- "finished workout" --> R["WorkoutRepository<br/>stable id, source auto/manual"]
  R -- "signed in + consent" --> PQ[("pending queue<br/>SharedPreferences<br/>per account, ≤200 rows, ≤30 days")]
  PQ -- "insert, ignore duplicates" --> PG[("Supabase workouts")]
  R -- "signed out / no consent" --> Mem["in-memory, this session only"]
```

Detection is live while the app runs. On iPhone it is complemented by two history paths (3.4). Thresholds, tolerances and the Android limitation are in [`app/lib/features/workouts/README.md`](../app/lib/features/workouts/README.md).

### 3.4 History backfill (iPhone)

```mermaid
flowchart TB
  CMH["CoreMotion activity history<br/>(≤ 24 h, high confidence only)"] --> Rep["replay through a fresh detector<br/>fake clock, normal minimums"]
  Rep --> Dart["Dart: on cold start and resume<br/>→ reviews on Today"]
  Rep --> Sw["Swift: BGAppRefreshTask<br/>com.wearablecompanion.workouts.refresh"]
  Dart --> Card["“Did you walk 09:10–09:45?”<br/>Save / Discard"]
  Sw --> Notif["notification “Looks like you walked 35 min — tap to log it”"]
  Notif --> Dart
  Card -- Save --> Repo["WorkoutRepository.save<br/>stable id, source auto"]
```

Reviews are never saved automatically. Separate cursors (`workouts.refresh.checked` for the native task, a per-account checkpoint for Dart) mean a reminder never consumes a review. The shared golden fixture `app/test/fixtures/workout_motion_history.json` keeps the Dart and Swift replay identical.

### 3.5 Export and delete

```mermaid
flowchart LR
  Ex["Settings → Export my data"] --> EF1["export-data"]
  EF1 --> J["JSON file: profile, consent events, connection status,<br/>daily_metrics, coach_messages, workouts"]
  Del["Settings → Delete health data / Delete account"] --> EF2["delete-account"]
  EF2 --> Rev["revoke the Google token (best effort)"]
  Rev --> RPC["delete_user_health_data (service role)"]
  RPC --> Rows["daily_metrics, sync_queue, insights, coach messages,<br/>feedback, workouts, connection, Vault token"]
  EF2 -- "account only" --> Auth["consent rows, then the auth user (cascade)"]
  Del --> Loc["app clears this account's pending workout queue"]
```

- `export-data` pages through the caller's own rows. Tokens, Vault IDs and the Google health user ID are not included; the connection appears only as status, timestamps and scopes.
- `delete-account` attempts token revocation, then removes the data through the service-only `delete_user_health_data` function. Health-only deletion records the withdrawal of consent; account deletion also removes consent rows and the auth user, and the remaining rows cascade.
- After a successful server deletion the app clears the account's local pending workouts (`clearLocalWorkoutData`); a failure there is reported but not shown to the user.

## 4. Data model (Postgres)

RLS is enabled on **all 21 tables**. Clients can read their own rows; the service role writes health data. Every `SECURITY DEFINER` function sets `search_path = ''`.

| Table | Purpose and key columns | Written by |
|---|---|---|
| `profiles` | user_id PK, display_name, timezone, `health_consent_at`, `coach_consent_at`, `sharing_consent_at` | trigger on signup; user updates own row |
| `consent_events` | audit trail: kind (`health_data`, `ai_coach`, `friend_sharing`), granted, at. A trigger keeps `profiles.*_consent_at` in step | user inserts |
| `health_connections` | user_id PK, health_user_id UNIQUE, `refresh_token_secret_id` (Vault), scopes, status (active/revoked/error), last_synced_at | service role |
| `daily_metrics` | (user_id, date) PK; sleep (minutes, efficiency, stages, bedtime, wake time), resting_hr, hrv_ms, spo2_avg, steps, active_zone_min, active_min, total_calories, exercise_count, is_demo | service role |
| `sync_queue` | data_type, date, status (pending/running/done/failed), attempts, run_after, last_error; unique pending key | service role |
| `user_sync_rate_limits` | user_id (cascades on account deletion), last_called_at; atomic 60-second cooldown for manual worker calls | service role |
| `coach_messages` | thread_id, role, content, `facts_json` (tool results), created_at | service role |
| `weekly_insights`, `summary_feedback` | prepared but not used by the app yet | – |
| `workouts` | id (client UUID), user_id, type (walk/run/bike), source (auto/manual), started_at, ended_at, steps, distance_m, calories, weight_kg; checks bound a workout to 24 h | user inserts (RLS requires health consent), deletes own |
| `daily_rings` | (user_id, date) PK; progress of the Sleep, Move and Wind-down rings (0–1), the goals they were measured against, points (0–100) | service role (`apply_game_state`) |
| `characters`, `point_events`, `streaks` | Ozzie (name, level, xp, mood), the points ledger and the streaks; see 7 | service role (`apply_game_state`) |
| `friendships`, `friend_invites`, `high_fives` | friends (one row per pair), single-use invite codes, and one high-five per friend per day; see 7 | RPCs only (`accept_friend_invite`, `create_friend_invite`, `send_high_five`, `remove_friend`) |
| `invite_attempts` | wrong invite codes per user, for the guessing limit | `accept_friend_invite` only; no client access |
| `tasks`, `challenges`, `challenge_members`, `team_streaks` | game-layer schema for challenges (a later phase). Present with RLS, no app code uses them yet | – |

Friends read each other's data only through the `get_friend_board()` security-definer RPC, which returns game fields only, and only when both people share.

## 5. Flutter app

- **Stack:** Flutter stable, Riverpod, go_router, supabase_flutter, fl_chart, google_sign_in, flutter_web_auth_2, intl, share_plus, flutter_local_notifications, flutter_activity_recognition, pedometer.
- **Layers:** `lib/core` (theme, router, shared widgets), `lib/data` (auth, profile, health and coach repositories and Riverpod providers; screens never call the network directly), `lib/features/<feature>` for each screen. Workouts keep their own `domain/` (detector, backfill, notification bridge), `data/` (sources, repository, pending queue, history source, local notifications) and `ui/`.
- **Navigation:** onboarding and consent → sign in → connect Google Health → shell with four tabs: **Today**, **Trends**, **Coach**, **Settings**. Auto-detect workouts lives on Today and in Settings → Workout detection. The Play screen is a placeholder and is not in the tab bar.
- **Design:** one theme with light and dark modes, shared cards and a usual-range bar. "Usual" is the 28-day median ("typical"); the usual range is the 10th to 90th percentile, never narrower than a fixed margin (15 min of sleep, 2 bpm, 10% of steps).
- **iOS native:** `Runner/WorkoutMotionHistory.swift` (CoreMotion history, pedometer, BGAppRefreshTask, UserDefaults checkpoints) and `RunnerTests`.

## 6. Repo layout

```
nazir/
  README.md, .env.example   # every variable name, no values (docs/SETUP.md)
  docs/                     # ARCHITECTURE, PLAN, SETUP, API_NOTES, COACH_EVAL, TECHNICAL_REPORT,
                            # COST_REPORT, USER_GUIDE, IPHONE_TEST_CHECKLIST, USER_TEST_PROTOCOL, screenshots/
  app/                      # Flutter project
    lib/{core,data,features/{auth,today,trends,coach,settings,play,workouts}}
    test/                   # widget, domain and golden tests; test/screenshots (on demand)
    ios/{Runner,RunnerTests}
  supabase/
    migrations/             # one baseline schema; add new files for later changes
    functions/{_shared,health-oauth-start,health-oauth-callback,health-webhook,sync-worker,coach,export-data,delete-account}/
    config.toml
```

Development runs against a hosted Supabase dev project, because webhooks need a public HTTPS endpoint. Local Supabase covers schema and unit work.

## 7. Play: rings, points, streaks and Ozzie

Optional, outside the required MVP (see PLAN.md). Phase 1 (rings, points, streaks, Ozzie) and phase 2 (friends, the weekly league, high-fives) are built; challenges and push notifications are later phases.

- **Scoring runs on the server.** After each sync, `sync-worker` reads the user's real (not demo) `daily_metrics` for the last 121 days and calls `computeGame` in `supabase/functions/_shared/game.ts`, a pure, tested function. `apply_game_state` stores the result in one transaction. A scoring error never fails sync jobs.
- **Three rings a day, measured against the user's own usual** (the median of the previous 28 days, as on Today; defaults until there are 7 days):
  - Sleep (30 points): last night's sleep against a goal of 7 hours, or the usual if longer, capped at 8 hours.
  - Move (30 points): steps against the usual plus 5 percent (4,000 to 12,000), or 22 active-zone minutes.
  - Wind-down (20 points): the bedtime that starts the next night, at most 30 minutes after the usual bedtime, fading to zero over the next hour.
  - All three closed adds 20, so a day is worth 100 points at most.
- **Points** for the last 35 days are rewritten on every run; older points stay, and XP is their sum. Level n starts at 25 × n × (n − 1) XP (`game_level` in SQL, `levelForXp` in the app).
- **Streaks:** `any_goal` (at least one ring), `step_goal` (Move) and `sleep_window` (Wind-down). An unfinished today never breaks a streak, and one missed day every 7 days is forgiven.
- **Ozzie's mood** (sleepy, proud, energized, sluggish or content) comes from last night and the last two days. Ozzie, the companion, is named for our teammate Oğuz. The app draws him in code (`app/lib/features/play/ozzie/`) and holds him still with Reduce Motion.
- "Delete health data" also deletes `daily_rings`, because its goals come from health data. Points, streaks and the character stay (section 5 of HANDOFF.md).
- **Friends (phase 2).** People become friends with a single-use invite code (8 characters without look-alikes such as 0/O or 1/I/L, valid 7 days; `create_friend_invite` reuses an open one). `accept_friend_invite` limits wrong codes to 10 an hour per user and returns a status instead of raising, so failed attempts are recorded. Each person can have at most 100 friends.
- **Sharing is opt-in and works both ways.** The `friend_sharing` consent event turns it on or off. `get_friend_board()` shows a friend's name, level, Ozzie's mood, points today and this week (Monday to Sunday in their time zone), `any_goal` streak and today's rings only when both people share; otherwise the row carries just the id, so the app can say how many friends are not sharing yet. Health numbers (sleep minutes, steps, heart rate) are never on the board.
- **High-fives:** one per friend per day, only between friends who both share (`send_high_five`).
- **Display names** are what friends see. They start as the Google name, or empty ("Friend" on boards), never the e-mail prefix, and can be changed on the invite screen.
- The app shows the league on Play (top three and the gap to the next person), a League screen (this week, today or streaks; high-five; long-press to remove a friend) and an Invite screen (share or copy the code, enter a code, sharing switch, name).

## 8. Risks
- Testing-mode refresh tokens expire after about 7 days (section 1). Publish the consent screen or have testers reconnect weekly.
- Fitbit Air may not report every data type (SpO2 and HRV are device-dependent). The UI hides cards with no data.
- Webhook timing is unpredictable for a live demo. Mitigation: **Sync now** plus a pre-connected demo account.
- Timezones: dailyRollUp uses civil dates. We store the user's timezone and key everything by local date. Timezone validation is in the report's known risks.
- iPhone background and CoreMotion behaviour has not been verified on a device; see [IPHONE_TEST_CHECKLIST.md](IPHONE_TEST_CHECKLIST.md).

## Verification
- `supabase db reset` applies the migrations; the database layer was also tested on a real PostgreSQL with separate users (see the report's security section).
- Deno tests for the Edge Functions and shared code (signature verification, queue idempotency, mapping, coach tools and handler): `npx -y deno test --config supabase/functions/deno.json supabase/functions`.
- Flutter tests: `cd app && flutter test` (widget, domain, repository and golden tests). Screenshot generation: `SCREENSHOTS=1 flutter test --tags screenshots test/screenshots`.
- Coach evaluation: 26 questions over 8 fixture users, three repeats each ([COACH_EVAL.md](COACH_EVAL.md)).
- Connect a real Fitbit Air account and compare the last 7 days of `daily_metrics` with the Google Health app by hand.

Sources: developers.google.com/health/webhooks, /health/migration/api-specifications, /health/app-verification, /health/release-notes
