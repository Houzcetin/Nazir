# Setup

> **New environment (2026-12-22).** Supabase project `ubgldtjpkeqyjhlsdtcj` (Frankfurt) has the baseline schema, all 7 Edge Functions, both Vault entries, the cron job, and these function secrets: `GOOGLE_OAUTH_CLIENT_ID`, `OAUTH_STATE_SECRET`, `HEALTH_WEBHOOK_SECRET`, `SYNC_CRON_SECRET`.
> Still to do: `GOOGLE_OAUTH_CLIENT_SECRET` and `ANTHROPIC_API_KEY` function secrets, Google sign-in and redirect URLs in Supabase Auth, the new redirect URIs on the Google web client, the iOS OAuth client for `com.houzcetin.nazir`, the App Store Connect record, Codemagic, and the Google Health webhook subscriber (set a new `HEALTH_WEBHOOK_SECRET` then; the current value was not kept). Until the Google secret is set, `sync-worker` answers 500.
> "Done" and "verified" dates below come from the earlier repository's environment.

Secrets (keys, passwords) live only in `.env`, which is git-ignored. Flutter public settings live in the git-ignored `.env.json`, and local iOS Google IDs live in the git-ignored `app/ios/Flutter/Google.xcconfig`. This file holds IDs and steps only.

## Before enabling the coach: set an Anthropic spend limit

**Set a low spend limit in the [Anthropic Console](https://console.anthropic.com/) before deploying
the coach or running the eval.** Check that the limit applies to the workspace used by your API
key. Request caps help bound usage, but tool calls, retries and retained chat history also consume
tokens, so configure the provider spend limit too. The eval runs on your own computer; enter its
key only at the prompt in [Re-measure with Sonnet](COACH_EVAL.md#re-measure-with-sonnet), never in
a file or this environment.

## Web app with real data (since 2026-12-03)

The Pages workflow publishes two builds of the same code:

- `https://houzcetin.github.io/Nazir/`: the demo, with sample data and no sign-in.
- `https://houzcetin.github.io/Nazir/app/`: the real app, with Google sign-in through Supabase's redirect flow. It is built only when the repository variables `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` exist (Settings > Secrets and variables > Actions > Variables). Both values are public.

One-time setup: Supabase > Authentication > URL Configuration > Redirect URLs must include `https://houzcetin.github.io/Nazir/app/**`. The Google web client already allows Supabase's `/auth/v1/callback`.

On the web, Google Health cannot be connected, because the connect flow returns to the app's URL scheme. Connect once from the phone app; sync runs on the server, so the data then shows on the web too. Workout detection needs phone sensors and is off on the web.

## Coach provider

**Current: Claude (Anthropic).** The coach ran on Gemini's free tier on 2026-12-03 (16:00 to 17:00 UTC) and went back to Claude because answers took about 23 s. To switch providers, change the secrets below, update the disclosure in `app/lib/features/coach/widgets/coach_consent_card.dart`, and move `coachConsentSince` (app) and `COACH_CONSENT_SINCE` (secret) to the switch time so everyone agrees to the new text. Current cut-off: `2026-12-03T16:30:00Z` (after the last Gemini-era consent). Never set it in the future: consent given before it is refused.

### Gemini (OpenAI-compatible), kept for later

The coach Edge Function picks its model API from secrets, so no code change is needed to switch.

- `COACH_PROVIDER=openai` uses any OpenAI-compatible endpoint (`supabase/functions/coach/openai_compat.ts`). The default endpoint is Gemini's (`https://generativelanguage.googleapis.com/v1beta/openai`) and the default model `gemini-3.5-flash-lite`. Unset, the coach uses Anthropic as before.
- `COACH_OPENAI_API_KEY`: a key from https://aistudio.google.com/apikey. Enter it yourself as an Edge Function secret; never commit it.
- Optional: `COACH_MODEL`, and `COACH_OPENAI_BASE_URL` for Groq or a local Ollama (`http://<host>/v1`).
- `COACH_CONSENT_SINCE=2026-12-03T00:00:00Z`: coach consent given earlier (it named Anthropic) no longer counts, so everyone sees the new disclosure once. Keep it equal to `coachConsentSince` in `app/lib/data/profile_repository.dart`.

Privacy trade-off, agreed by the team: on Gemini's free tier Google may use prompts and answers to improve its products, and people at Google may read them. Every coach question sends the user's daily summaries, so the consent text says this plainly. Gemini's free tier must not be offered to users in the EEA, Switzerland or the UK; use the paid tier or another provider there. Free-tier quota errors show as "coach busy".

## Projects (Google Cloud 2026-11-11, Supabase 2026-12-22)

| Service | Value |
|---|---|
| Google Cloud project ID | `wearable-health-companion` |
| Google Cloud project number | `83744150851` (use this in webhook URLs) |
| Google Health API | enabled (`health.googleapis.com`) |
| Supabase organization | Wearable Health Companion (free plan) |
| Supabase project ref | `ubgldtjpkeqyjhlsdtcj` |
| Supabase URL | `https://ubgldtjpkeqyjhlsdtcj.supabase.co` |
| Supabase region | Frankfurt (`eu-central-1`) |

Dashboards:
- Google Cloud: https://console.cloud.google.com/home/dashboard?project=wearable-health-companion
- Supabase: https://supabase.com/dashboard/project/ubgldtjpkeqyjhlsdtcj

## Google Auth Platform (done 2026-11-12)

**OAuth consent screen**
- App name "Wearable Health Companion", user type External, publishing status **Testing**.
- Data access (7 scopes):
  - Non-sensitive: `openid`, `userinfo.email`, `userinfo.profile`.
  - Restricted (Google Health):
    - `https://www.googleapis.com/auth/googlehealth.sleep.readonly`
    - `https://www.googleapis.com/auth/googlehealth.activity_and_fitness.readonly`
    - `https://www.googleapis.com/auth/googlehealth.health_metrics_and_measurements.readonly`
    - `https://www.googleapis.com/auth/googlehealth.profile.readonly`
- Test users: 2 of 100 (both team members). **To do:** add every Fitbit Air tester under Audience → Test users.
- In "Testing" status, refresh tokens expire after 7 days (see PLAN.md).

**OAuth clients**

| Name | Type | Client ID | Settings |
|---|---|---|---|
| Web (Supabase sign-in + Google Health) | Web application | `83744150851-vu2gnmvalcrsm27rqlkp0uprenou7pe0.apps.googleusercontent.com` | Redirect URIs: `https://ubgldtjpkeqyjhlsdtcj.supabase.co/auth/v1/callback` and `https://ubgldtjpkeqyjhlsdtcj.supabase.co/functions/v1/health-oauth-callback` |
| Android (debug) | Android | `83744150851-pjmue2tse9gcn8pnnum08sbojtnk7ai0.apps.googleusercontent.com` | Package `com.wearablecompanion.wearable_companion`, SHA-1 of the project owner's debug keystore `3C:19:59:B9:06:40:2F:3F:47:C9:EA:56:69:76:7F:D3:A0:C1:44:0A` |
| iOS | iOS | `83744150851-ejo5s0dno0ugu4rqb22k0lvv8q6842l4.apps.googleusercontent.com` | Bundle ID `com.houzcetin.wearablecompanion` (old app; create a new iOS client for `com.houzcetin.nazir`) |

One web client serves both redirect flows. Its secret is in `.env` only and cannot be viewed again in the console; if it is lost, add a new secret on the client's page.

The Android client is tied to one machine's debug keystore. A teammate building on their own machine needs their SHA-1 added: either a second Android client, or a shared debug keystore.

## iOS Google sign-in configuration (done 2026-11-19)

1. In the Google Cloud project's **Google Auth Platform → Clients** (or **APIs & Services → Credentials**), open the **iOS** OAuth client for bundle ID `com.houzcetin.nazir`. Copy its client ID and **iOS URL scheme** (the reversed client ID). For example, `123-example.apps.googleusercontent.com` becomes `com.googleusercontent.apps.123-example`. If using a downloaded `GoogleService-Info.plist`, these are its `CLIENT_ID` and `REVERSED_CLIENT_ID` values; that file does not need to be added to the app.
2. From the repository root, create the local build settings file:

   ```sh
   cp app/ios/Flutter/Google.xcconfig.example app/ios/Flutter/Google.xcconfig
   ```

   Replace both placeholders in `Google.xcconfig`:

   ```xcconfig
   GOOGLE_IOS_CLIENT_ID = YOUR_IOS_CLIENT_ID.apps.googleusercontent.com
   GOOGLE_REVERSED_CLIENT_ID = com.googleusercontent.apps.YOUR_IOS_CLIENT_ID
   ```

   Keep real values in `Google.xcconfig`; only the placeholder `.example` file belongs in version control. Debug, Release and Profile each optionally include it with `#include? "Google.xcconfig"`, so a missing local file does not cause an xcconfig include error. Google sign-in still requires valid values.
3. Set `GOOGLE_IOS_CLIENT_ID` in the root `.env.json` to the **same iOS client ID**, alongside `GOOGLE_WEB_CLIENT_ID` (the web OAuth client ID) and the existing public Supabase settings. Xcode build settings do not automatically become Dart defines. On a Mac, launch from `app/` with:

   ```sh
   flutter run --dart-define-from-file=../.env.json
   ```

Verified against the cached `google_sign_in` **7.2.0** README/initialization source and the locked `google_sign_in_ios` **6.3.8** README/Swift implementation: `CFBundleURLTypes` → `CFBundleURLSchemes` must contain the reversed client ID even when Dart supplies `clientId`. `Runner/Info.plist` reads it from `$(GOOGLE_REVERSED_CLIENT_ID)` and supplies the optional native `GIDClientID` default from `$(GOOGLE_IOS_CLIENT_ID)`. Dart initialization takes precedence over that default; this app still requires the iOS Dart define. The web/server client ID is already passed from Dart, so `GIDServerClientID` is unnecessary.

Verified on 2026-11-19: Xcode build and Google sign-in on an iPhone 17 Pro (iOS 26.5).

**Running on an iPhone.** CocoaPods must be installed (the `flutter_activity_recognition` plugin has no Swift Package Manager support). For a free Apple ID, add your own `DEVELOPMENT_TEAM = <team id>` to the git-ignored `Google.xcconfig`; never commit a team ID. Install with `flutter run --release -d <device>`, since debug builds only start while attached to Flutter. Apps signed with a free Personal Team expire after 7 days and need reinstalling.

## iPhone without a Mac: Codemagic + TestFlight

`codemagic.yaml` at the repo root has one workflow, `ios-testflight`. It builds a release ipa on a Codemagic Mac, signs it for App Store distribution, and uploads it to App Store Connect for TestFlight, for internal testers and for external groups with a public link. It never submits to App Store review.

**Public link (external testing).** Internal testers need the invitation email. For anyone else, or when that email does not arrive, use an external group: App Store Connect > TestFlight > External Testing > a group > add a build, then turn on **Public Link** in the group. Adding the first build sends it to Beta App Review (often about a day); later builds of the same version usually pass faster. Before that, fill in TestFlight > **Test Information**: beta app description, feedback email, contact details, a privacy policy URL, and **sign-in information for the reviewer**, since the app opens behind Google sign-in. Builds made before this change were marked internal only and cannot join an external group; start a new build. It runs only when started from the Codemagic dashboard.

Needs an active Apple Developer Program membership. Set up once (values go in Codemagic, never in git):

- Apple Developer > Identifiers: the App ID `com.houzcetin.nazir`.
- App Store Connect: an app record with that bundle ID. Its numeric Apple ID (App Information) is `APP_STORE_APPLE_ID`.
- App Store Connect > Users and Access > Integrations > Team Keys: an API key with the App Manager role. Add it in Codemagic under Team integrations > Developer Portal with the name `codemagic_asc`.
- Codemagic > app > Environment variables, group `app_config`: `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, `GOOGLE_WEB_CLIENT_ID`, `GOOGLE_IOS_CLIENT_ID` (mark the keys Secret) and `APP_STORE_APPLE_ID`.

The build writes the git-ignored `ios/Flutter/Google.xcconfig` and `.env.json` from these variables and sets the build number to the latest TestFlight build plus one. `Info.plist` declares `ITSAppUsesNonExemptEncryption = false` (standard HTTPS only), so builds do not wait on export compliance. `.p8`, `.p12` and provisioning files are git-ignored.

## Supabase Google sign-in (done 2026-11-12)
Configured in `supabase/config.toml` under `[auth.external.google]` and pushed with:
```
supabase config push --project-ref ubgldtjpkeqyjhlsdtcj
```
- Client IDs: web first, then iOS and Android (authorized for native sign-in).
- The secret is read from `GOOGLE_OAUTH_CLIENT_SECRET` in `.env` when pushing; it is not in the file.
- Other settings in `config.toml` were aligned with the hosted project's defaults so a push changes only what we intend. Always read the push preview before confirming.

## Open items from the first flow (2026-11-12)
- **Nonce check (changed 2026-11-19):** `skip_nonce_check = true`. Android worked with the check on, but iOS sign-in failed with it ("could not be verified"): the Google iOS SDK sets its own nonce, which cannot be passed to Supabase. Supabase still verifies the token signature, audience (our client IDs) and expiry.
- **Emulator needs a Google Play image:** sign-in fails on images without the Play Store. Use an AVD built from `system-images;android-35;google_apis_playstore;x86_64` with a test-user Google account added.
- **Account not linked to Google Health (verified 2026-11-12):** for a Google account that has never set up the Fitbit or Google Health app, `users/me/identity` returns `400 FAILED_PRECONDITION` "The account is not linked to Google Health." The callback reports this as `not_linked` and the app asks the user to set up the app first. A real connection needs a tester whose account has a Google Health profile.
- **Callback logs:** `health-oauth-callback` logs the failure reason and, for Health API errors, Google's status and message (never tokens). Read them with `supabase logs --remote=ubgldtjpkeqyjhlsdtcj --search "health-oauth" --since 1h`.
- **iOS configuration (done 2026-11-19):** the reversed-client URL scheme and native client ID now use local xcconfig build settings (see above). Xcode build and iPhone sign-in verified on 2026-11-19.
- **Google Health wire shapes:** 13 `UNVERIFIED` markers in code (the wire-shape assumptions and the webhook keyset layout) in `supabase/functions/_shared/google.ts` and `mapping.ts`. Fixtures are synthetic. Check them against a real account first.
- **First sync takes several runs:** the 35-day backfill is 324 jobs; one `sync-worker` call handles at most 200 jobs or about 40 seconds.
- **Scheduled sync:** solved in Stage 5. pg_cron calls `sync-worker` with an `x-cron-secret` header instead of a key in `Authorization` (see below).

## Demo data without a device
`seed_demo_metrics(p_user_id, p_days)` is a service-role-only RPC that inserts rows flagged `is_demo`. It refuses if the user has real rows. The app shows a "Demo data" chip for such rows. Demo rows appear on Today even before Google Health is connected (only after health-data consent), with a "Sample data, not from your device" note.

## Stage 5 backend (done 2026-11-13)
**Function secrets** (`supabase secrets set`, values only in `.env`; [`.env.example`](../.env.example) lists every name):
- `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`: injected by hosted Supabase, so you do not set them. They are needed in `.env` only for local runs.
- `GOOGLE_OAUTH_CLIENT_ID`, `GOOGLE_OAUTH_CLIENT_SECRET`: the web OAuth client, used by `health-oauth-start`, `health-oauth-callback` and `sync-worker`.
- `OAUTH_STATE_SECRET`: signs the OAuth `state` (random, 32+ bytes).
- `ANTHROPIC_API_KEY`: the coach's server-side Claude key. Complete the **Anthropic spend-limit step above first**.
- `HEALTH_WEBHOOK_SECRET`: Google sends `Bearer <secret>` in `Authorization` on every webhook call.
- `SYNC_CRON_SECRET`: pg_cron sends it to `sync-worker` in `x-cron-secret`.
- Optional: `COACH_MODEL` (default `claude-sonnet-5-5`), `COACH_DAILY_LIMIT` (default 30, clamped to
  at most 100 questions per user), `COACH_GLOBAL_DAILY_LIMIT` (default 500 questions across all users).
  Invalid or nonpositive limits use the defaults. Both use a rolling 24-hour window. Each question
  allows at most 3 model calls with `max_tokens: 1500` each; the model override remains available.

**Apply the database schema (`supabase db push`) before deploying the coach.** Its
service-role-only `reserve_coach_question` RPC checks both limits and saves the user question in
one transaction. A shared advisory lock serializes reservations across users. Accepted questions
remain counted even if the model fails; chat logs are retained. The per-user cap returns
`429 daily_limit`; the shared cap returns `503 coach_busy` with a readable message in the app.

How the limits behave:
- Both limits are **rolling 24 hours**, not calendar days: a question counts for 24 hours after it was accepted.
- A failed model attempt **still uses its reservation**. This is intentional, so repeated failures are also bounded. The question stays in the chat log.
- Reservations take two locks in a fixed order: the user's lock first, then the shared lock. Concurrent requests from one user and from many users therefore cannot exceed either limit.
- In the app, neither `daily_limit` nor `coach_busy` offers a Retry button, because retrying now cannot succeed; the message says to try later.

**App settings** are not function secrets. They go in the git-ignored `.env.json` (`SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, `GOOGLE_WEB_CLIENT_ID`, `GOOGLE_IOS_CLIENT_ID`) and are passed with `flutter run --dart-define-from-file=../.env.json`. The Android client needs no ID in the app; it is matched by package name and SHA-1.

**CLI only:** `SUPABASE_DB_PASSWORD` (read by the Supabase CLI) and `GOOGLE_CLOUD_PROJECT_NUMBER` (for manual gcloud/curl calls). Our code reads neither.

**Vault entries** (read by `run_scheduled_sync()`): `project_url` (`https://ubgldtjpkeqyjhlsdtcj.supabase.co`) and `sync_cron_secret` (same value as `SYNC_CRON_SECRET`). If either is missing, the cron job only enqueues and logs `scheduled_sync_missing_configuration`.

**Cron job** `scheduled-sync`, every 15 minutes: queues the last 2 days for every active connection, then calls `sync-worker`. Check runs with:
```sql
select status, start_time from cron.job_run_details d join cron.job j using (jobid)
 where j.jobname = 'scheduled-sync' order by start_time desc limit 5;
```
First run 2026-11-12 23:15 UTC: succeeded, `sync-worker` returned 200.

**Webhook subscriber** `projects/83744150851/subscribers/whc-main`, created 2026-11-12 with gcloud user credentials (`x-goog-user-project: wearable-health-companion`). Endpoint `.../functions/v1/health-webhook`, nine data types, policy `AUTOMATIC`. State **ACTIVE**, so both verification calls passed. If `HEALTH_WEBHOOK_SECRET` changes, PATCH the subscriber's `endpointAuthorization` too.

**Live checks (2026-11-13):** no session → 401 on `coach`, `export-data`, `delete-account`; webhook 401 without secret, 200 for verification with it, 401 for a bad signature. Export and both delete scopes were tested on throwaway email users (created and deleted again), never on a team account.

**To verify with a real device:** real notification bodies and signatures; scheduled sync fetching real data; Google token revoke on a real connection.

## Teammate access
Your teammate needs their own `.env`. Share it privately (not through the repo or chat). They also need to be invited to the Google Cloud project (IAM) and the Supabase organization (Team).
