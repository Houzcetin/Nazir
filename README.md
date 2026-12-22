<p align="center">
  <img src="docs/screenshots/readme/banner.png" alt="Nazir: see what changed from your usual in 10 seconds" width="100%">
</p>

<p align="center">
  <a href="https://github.com/Houzcetin/Nazir/actions/workflows/ci.yml"><img src="https://github.com/Houzcetin/Nazir/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <img src="https://img.shields.io/badge/Flutter-3.50-02569B?logo=flutter&logoColor=white" alt="Flutter 3.50">
  <img src="https://img.shields.io/badge/Supabase-Postgres%20%2B%20Edge%20Functions-3ECF8E?logo=supabase&logoColor=white" alt="Supabase">
  <img src="https://img.shields.io/badge/Google%20Health%20API-v4-4285F4?logo=google&logoColor=white" alt="Google Health API v4">
  <img src="https://img.shields.io/badge/AI%20coach-Claude-D97757" alt="AI coach: Claude">
</p>

<p align="center">
  <b>Nazir is a companion app for the Fitbit Air.</b><br>
  It reads sleep, heart rate and activity through the official Google Health API, shows what changed from your usual on one screen, and has an AI coach that explains changes using your own numbers.
</p>

<p align="center">
  <a href="https://houzcetin.github.io/Nazir/"><b>▶ Try the web demo</b></a> (sample data, no sign-in)
  &nbsp;·&nbsp;
  <a href="https://houzcetin.github.io/Nazir/app/">Real app on the web</a>
  &nbsp;·&nbsp;
  <a href="docs/USER_GUIDE.md">User guide</a>
</p>

<p align="center"><sub>The name blends <i>nabız</i> (pulse) and <i>nazar</i>, the blue bead that watches over you. Logo files are in <a href="docs/brand/nazir/">docs/brand/nazir</a>.</sub></p>

<p align="center"><sub>Semester project 15 · Gen-AI / Mechatronics Lab · Fall 2026</sub></p>

---

## Screenshots

<table>
  <tr>
    <td align="center"><img src="docs/screenshots/readme/today.png" width="160" alt="Today screen"></td>
    <td align="center"><img src="docs/screenshots/readme/trends.png" width="160" alt="Trends screen"></td>
    <td align="center"><img src="docs/screenshots/readme/coach.png" width="160" alt="Coach answer with a chart"></td>
    <td align="center"><img src="docs/screenshots/readme/workout.png" width="160" alt="Live workout card"></td>
    <td align="center"><img src="docs/screenshots/readme/play.png" width="160" alt="Play tab"></td>
  </tr>
  <tr>
    <td align="center"><b>Today</b><br><sub>What changed, in 10 seconds</sub></td>
    <td align="center"><b>Trends</b><br><sub>Week and month vs. usual</sub></td>
    <td align="center"><b>Coach</b><br><sub>Answers with charts</sub></td>
    <td align="center"><b>Workouts</b><br><sub>Auto-detected walks and runs</sub></td>
    <td align="center"><b>Play</b><br><sub>Rings, streaks and Ozzie</sub></td>
  </tr>
</table>

<sub>Screens from the web demo with sample data.</sub>

## Features

| | Feature | What it does |
|---|---|---|
| 📊 | **Today** | One screen for sleep, resting heart rate and activity. Each value sits on your own usual range and says how far it is from typical. |
| 📈 | **Trends** | Week and month charts, nights outside your usual range, and averages against your typical value. |
| 💬 | **AI coach** | Answers questions with your own numbers only. It draws a daily chart or a comparison card under the answer, offers follow-up questions and shows the numbers it used. Wellness wording only, never a diagnosis. |
| 🏃 | **Workout detection** | Spots walks, runs and bike rides, asks to start and stop them, and shows a live card and a summary. |
| 🏆 | **Play** *(optional)* | Daily rings, points, streaks, Ozzie the running buddy and a weekly friends league with invites and high-fives. |
| 🫀 | **Cardio fitness** | Fitbit's VO2 max on Today, with how it moved over the last weeks. Without a Fitbit value, the app estimates it the way Fitbit does without GPS runs: a range from resting heart rate, Active Zone Minutes, and an optional birth year, sex, height and weight (Jurca et al. 2005). With only a birth year, a rough single number from resting heart rate. A fitness test (12-minute run, 2.4 km run or 1.6 km walk, done with any watch or app) gives a closer number: enter the result and Today shows it for the next four months. With a birth year and sex in Settings, every value gets a level for your age and sex on the same scale as the tests. |
| 🔋 | **Fitbit battery** | Battery level and last sync of the paired tracker, like the Google Health app. |
| 🔒 | **Your data, your call** | Separate health-data consent, export, and delete everything in one tap. |

## How it works

```mermaid
flowchart TB
    subgraph SYNC["1 · Sync: health data in"]
        direction LR
        F[Fitbit Air] --> G[Google Health API v4] -->|webhook, pg_cron, manual| W[sync-worker<br>Edge Function] --> DB[(Postgres<br>daily aggregates<br>RLS + Vault)]
    end
    subgraph USE["2 · Use: app and coach"]
        direction LR
        A[Flutter app<br>iOS · Android · Web] -->|question| C[coach<br>Edge Function] <-->|tool loop| L[Claude]
    end
    SYNC -->|"your own daily values"| USE
```

- Only **daily aggregates** are stored, never raw streams. Google tokens are encrypted in Supabase Vault and every table has row-level security.
- The coach answers through **tools** that read the user's own daily values, so each number in an answer comes from the database. Answers with numbers but no tool call are refused.
- More detail is in the [architecture](docs/ARCHITECTURE.md) and the [technical report](docs/TECHNICAL_REPORT.md).

## Tech stack

| Layer | Technology |
|---|---|
| App | Flutter 3.50 / Dart, Riverpod, go_router, fl_chart |
| Backend | Supabase: Postgres, RLS, Vault, pg_cron, Edge Functions (Deno) |
| Health data | Google Health API v4 (Fitbit Air) |
| AI coach | Claude through a tool loop, with an OpenAI-compatible adapter (for example Gemini) behind `COACH_PROVIDER` |
| CI / hosting | GitHub Actions, GitHub Pages (web demo and web app), Codemagic (iOS) |

## Quick start

Requires Flutter (stable channel).

**Demo mode: no backend, no device.** `DEMO_MODE=true` fills every screen with built-in sample data. Nothing is sent to a server, and export and delete are disabled. The screens carry no "Demo data" label, so the demo looks like the real app; the real app still labels sample rows before a user connects.

```bash
cd app
flutter run -d chrome --dart-define=DEMO_MODE=true
```

```bash
flutter build web --dart-define=DEMO_MODE=true --release   # output in app/build/web
```

**Full app.** Copy `.env.example` to `.env`, create `.env.json` as described in `.env.example`, and never commit either file. Without `.env.json` the app still runs as an offline shell.

```bash
cd app
flutter run --dart-define-from-file=../.env.json
```

Backend setup (project IDs, console steps, coach provider, web sign-in) is in [docs/SETUP.md](docs/SETUP.md).

## Project layout

```
app/        Flutter app (Android, iOS and web)
supabase/   Postgres migrations and Edge Functions
docs/       Plan, architecture, reports, guides, screenshots
```

## Continuous integration

`.github/workflows/ci.yml` runs on every pull request and push to `main`:
- `flutter analyze` and `flutter test` with Flutter 3.50.0;
- the workout tests on Chrome;
- the Deno tests and type checks for the Edge Functions.

It uses no secrets. Every push to `main` also deploys the web demo to GitHub Pages. To run the same checks locally, see [`app/lib/features/workouts/README.md`](app/lib/features/workouts/README.md) and [`supabase/functions/README.md`](supabase/functions/README.md).

## Project status

**Done**
- [x] Course stages 1–6: Google sign-in with a separate health-data consent, Google Health connection, sync (manual, scheduled and webhook), the Today summary with usual ranges, week and month Trends, and the AI coach with its evaluation.
- [x] Export and delete.
- [x] Automatic workout detection with start and stop prompts, notifications and iPhone history suggestions.
- [x] Stage 9 documents: [user guide](docs/USER_GUIDE.md), [technical report](docs/TECHNICAL_REPORT.md), [architecture](docs/ARCHITECTURE.md) and a [cost report](docs/COST_REPORT.md) skeleton.
- [x] Builds and signs in on an iPhone 17 Pro with iOS 26.5 (verified 2026-11-19).
- [x] Web demo and web app on GitHub Pages.

**Open**
- [ ] On an iPhone: background notifications, the background refresh task, motion-history suggestions and the `RunnerTests` suite ([checklist](docs/IPHONE_TEST_CHECKLIST.md)).
- [ ] Test with a real Fitbit Air account. The Google Health data shapes are not verified yet.
- [ ] The Stage 7 five-user beta ([protocol](docs/USER_TEST_PROTOCOL.md)).
- [ ] Open security items from the QA review: secure storage on the device, export scope and the default display name (see "Known risks and planned fixes" in the technical report).
- [ ] Real figures in the cost report.

Play is optional and not part of the required MVP. Challenges and push notifications come later.

## Docs

| Topic | Link |
|---|---|
| State, backlog, decisions and gotchas | [HANDOFF](docs/HANDOFF.md) |
| Plan and roadmap | [PLAN](docs/PLAN.md) |
| Architecture | [ARCHITECTURE](docs/ARCHITECTURE.md) |
| Google Health API notes | [API_NOTES](docs/API_NOTES.md) |
| Setup: project IDs and console steps | [SETUP](docs/SETUP.md) |
| Technical report and cost report | [TECHNICAL_REPORT](docs/TECHNICAL_REPORT.md) · [COST_REPORT](docs/COST_REPORT.md) |
| Coach evaluation | [COACH_EVAL](docs/COACH_EVAL.md) |
| User guide, iPhone checklist, user test protocol | [USER_GUIDE](docs/USER_GUIDE.md) · [IPHONE_TEST_CHECKLIST](docs/IPHONE_TEST_CHECKLIST.md) · [USER_TEST_PROTOCOL](docs/USER_TEST_PROTOCOL.md) |
| Screenshots, including demo mode on the web | [screenshots](docs/screenshots/README.md) |

## Privacy and principles

- 🩺 **Wellness wording only.** No diagnosis and no medical claims.
- 🗄️ **Store daily aggregates only**, never raw streams. Encrypt tokens.
- ✅ **Explicit consent**, a privacy notice and a delete option (KVKK).

## Team

**Oğuz Çetin** and **Aleksandr Gordeev**.

The first app shell, schema and architecture come from Aleksandr's `algordeev/health-app`. Nothing is copied from other teams.
