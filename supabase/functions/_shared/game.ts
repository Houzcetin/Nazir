import { addDays, localDate } from "./dates.ts";

/**
 * The Play game layer: daily rings, points, streaks and Ozzie's mood.
 * Pure functions over daily_metrics rows; the sync worker stores the result
 * with the apply_game_state RPC. Rings compare each day with the user's own
 * usual (the median of the previous 28 days, as on Today), so a beginner and a
 * marathoner have the same chance to close them.
 */

export const RULE_VERSION = 1;
/** Points per ring at 100 percent, plus a bonus when all three close: 100 a day at most. */
export const POINTS = { sleep: 30, move: 30, windDown: 20, allRings: 20 } as const;
/** Days whose points are rewritten on every run. Older points stay as they are. */
export const SCORED_DAYS = 35;
/** Days whose rings feed streaks. */
export const STREAK_DAYS = 92;
const BASELINE_DAYS = 28;
const MIN_SAMPLES = 7;
/** Days of daily_metrics to read: the streak window plus a baseline for its first day. */
export const HISTORY_DAYS = STREAK_DAYS + BASELINE_DAYS + 1;

export const DEFAULT_SLEEP_GOAL_MIN = 420;
export const DEFAULT_STEP_GOAL = 7000;
/** Active-zone minutes that also close Move: 150 a week, spread over seven days. */
export const AZM_GOAL = 22;
/** 23:30 in night minutes (see nightMinutes). */
const DEFAULT_BEDTIME_MIN = 23 * 60 + 30;
const BEDTIME_GRACE_MIN = 30;
const BEDTIME_FADE_MIN = 60;

export interface GameMetrics {
  date: string;
  sleep_minutes: number | null;
  steps: number | null;
  active_zone_min: number | null;
  bedtime: string | null;
}

export interface RingDay {
  date: string;
  sleep_progress: number | null;
  move_progress: number | null;
  wind_down_progress: number | null;
  sleep_goal_min: number;
  step_goal: number;
  /** Local "HH:MM" the user should be in bed by on the evening of this date. */
  bedtime_target: string;
  points: number;
}

export interface PointEvent {
  date: string;
  source: "sleep" | "activity" | "recovery" | "bonus";
  rule_id: string;
  rule_version: number;
  points: number;
}

export type StreakKind = "any_goal" | "step_goal" | "sleep_window";

export interface StreakState {
  kind: StreakKind;
  current: number;
  best: number;
  last_date: string | null;
  freezes_left: number;
}

export type Mood = "energized" | "content" | "sleepy" | "sluggish" | "proud";

export interface GameState {
  /** First date whose rings and points are replaced. */
  from: string;
  rings: RingDay[];
  events: PointEvent[];
  streaks: StreakState[];
  mood: Mood;
  mood_reason: string;
}

function median(values: number[]): number | null {
  if (values.length < MIN_SAMPLES) return null;
  const sorted = [...values].sort((a, b) => a - b);
  const middle = (sorted.length - 1) / 2;
  return (sorted[Math.floor(middle)] + sorted[Math.ceil(middle)]) / 2;
}

function clamp(value: number, low: number, high: number): number {
  return Math.min(high, Math.max(low, value));
}

function round(value: number, step: number): number {
  return Math.round(value / step) * step;
}

/** Progress is kept to three decimals, as stored. */
function progress(value: number): number {
  return Math.round(clamp(value, 0, 1) * 1000) / 1000;
}

const clockFormatters = new Map<string, Intl.DateTimeFormat>();

/** Minutes after local midnight of an instant. */
export function localClockMinutes(instant: string, timeZone: string): number {
  let formatter = clockFormatters.get(timeZone);
  if (!formatter) {
    formatter = new Intl.DateTimeFormat("en-GB", {
      timeZone,
      hour: "2-digit",
      minute: "2-digit",
      hourCycle: "h23",
    });
    clockFormatters.set(timeZone, formatter);
  }
  const parts = formatter.formatToParts(new Date(instant));
  const part = (type: string) => Number(parts.find((item) => item.type === type)!.value);
  return part("hour") * 60 + part("minute");
}

/** Bedtimes after midnight count as late evening: 01:00 is 25:00, so medians do not wrap. */
function nightMinutes(clock: number): number {
  return clock < 12 * 60 ? clock + 24 * 60 : clock;
}

function clockText(minutes: number): string {
  const wrapped = ((minutes % 1440) + 1440) % 1440;
  const hours = Math.floor(wrapped / 60).toString().padStart(2, "0");
  const mins = (wrapped % 60).toString().padStart(2, "0");
  return `${hours}:${mins}`;
}

/** Rings and points for each date in [first, last], from metrics keyed by date. */
export function scoreRings(
  rows: GameMetrics[],
  first: string,
  last: string,
  timeZone: string,
): RingDay[] {
  const byDate = new Map(rows.map((row) => [row.date, row]));
  const bedtimes = new Map<string, number>();
  for (const row of rows) {
    if (row.bedtime) bedtimes.set(row.date, nightMinutes(localClockMinutes(row.bedtime, timeZone)));
  }
  function history<T>(date: string, read: (date: string) => T | null | undefined): T[] {
    const values: T[] = [];
    for (let back = 1; back <= BASELINE_DAYS; back++) {
      const value = read(addDays(date, -back));
      if (value !== null && value !== undefined) values.push(value);
    }
    return values;
  }

  const days: RingDay[] = [];
  for (let date = first; date <= last; date = addDays(date, 1)) {
    const row = byDate.get(date);
    const usualSleep = median(history(date, (d) => byDate.get(d)?.sleep_minutes));
    const usualSteps = median(history(date, (d) => byDate.get(d)?.steps));
    // Wind-down for this date is the bedtime that starts the next night, which the
    // next date's sleep record holds; its usual comes from the nights before it.
    const night = addDays(date, 1);
    const usualBedtime = median(history(night, (d) => bedtimes.get(d)));

    const sleepGoal = usualSleep === null
      ? DEFAULT_SLEEP_GOAL_MIN
      : clamp(round(usualSleep, 5), 420, 480);
    const stepGoal = usualSteps === null
      ? DEFAULT_STEP_GOAL
      : clamp(round(usualSteps * 1.05, 100), 4000, 12000);
    const bedtimeTarget = usualBedtime === null ? DEFAULT_BEDTIME_MIN : round(usualBedtime, 5);

    const sleep = row?.sleep_minutes ?? null;
    const steps = row?.steps ?? null;
    const azm = row?.active_zone_min ?? null;
    const bedtime = bedtimes.get(night) ?? null;

    const sleepProgress = sleep === null ? null : progress(sleep / sleepGoal);
    const moveProgress = steps === null && azm === null ? null : progress(
      Math.max(steps === null ? 0 : steps / stepGoal, azm === null ? 0 : azm / AZM_GOAL),
    );
    const windDownProgress = bedtime === null
      ? null
      : progress(1 - Math.max(0, bedtime - bedtimeTarget - BEDTIME_GRACE_MIN) / BEDTIME_FADE_MIN);

    days.push({
      date,
      sleep_progress: sleepProgress,
      move_progress: moveProgress,
      wind_down_progress: windDownProgress,
      sleep_goal_min: sleepGoal,
      step_goal: stepGoal,
      bedtime_target: clockText(bedtimeTarget),
      points: 0,
    });
  }
  for (const day of days) {
    day.points = pointEvents(day).reduce((sum, event) => sum + event.points, 0);
  }
  return days;
}

function closed(value: number | null): boolean {
  return value !== null && value >= 1;
}

export function allClosed(day: RingDay | undefined): boolean {
  return !!day && closed(day.sleep_progress) && closed(day.move_progress) &&
    closed(day.wind_down_progress);
}

/** The ledger rows for one day. Rings with no points produce no row. */
export function pointEvents(day: RingDay): PointEvent[] {
  const events: PointEvent[] = [];
  function add(source: PointEvent["source"], ruleId: string, points: number): void {
    if (points > 0) {
      events.push({ date: day.date, source, rule_id: ruleId, rule_version: RULE_VERSION, points });
    }
  }
  add("sleep", "sleep_ring", Math.floor((day.sleep_progress ?? 0) * POINTS.sleep));
  add("activity", "move_ring", Math.floor((day.move_progress ?? 0) * POINTS.move));
  add("recovery", "wind_down_ring", Math.floor((day.wind_down_progress ?? 0) * POINTS.windDown));
  if (allClosed(day)) add("bonus", "all_rings", POINTS.allRings);
  return events;
}

const STREAK_RULES: Record<StreakKind, (day: RingDay) => boolean> = {
  any_goal: (day) =>
    closed(day.sleep_progress) || closed(day.move_progress) || closed(day.wind_down_progress),
  step_goal: (day) => closed(day.move_progress),
  sleep_window: (day) => closed(day.wind_down_progress),
};
const FREEZE_EVERY_DAYS = 7;

/**
 * A streak counts consecutive qualifying days up to today. Today only adds to it:
 * an unfinished today never breaks it. One missed day is forgiven (a freeze) when
 * no other freeze was used in the 7 days after it.
 */
export function streak(kind: StreakKind, days: RingDay[], today: string): StreakState {
  const byDate = new Map(days.map((day) => [day.date, day]));
  const first = days.length ? days[0].date : today;
  const qualifies = (date: string) => {
    const day = byDate.get(date);
    return !!day && STREAK_RULES[kind](day);
  };

  let date = qualifies(today) ? today : addDays(today, -1);
  let current = 0;
  let lastDate: string | null = null;
  let lastFreeze: string | null = null;
  while (date >= first) {
    if (qualifies(date)) {
      current++;
      lastDate ??= date;
    } else {
      const before = addDays(date, -1);
      const freezeReady = lastFreeze === null ||
        Date.parse(lastFreeze) - Date.parse(date) >= FREEZE_EVERY_DAYS * 86400000;
      if (current === 0 || !freezeReady || before < first || !qualifies(before)) break;
      lastFreeze = date;
    }
    date = addDays(date, -1);
  }

  // Best within the window: the longest run with the same freeze rule.
  let best = 0;
  let run = 0;
  let runFreeze: string | null = null;
  for (let d = first; d <= today; d = addDays(d, 1)) {
    if (qualifies(d)) {
      run++;
    } else {
      const after = addDays(d, 1);
      const freezeReady = runFreeze === null ||
        Date.parse(d) - Date.parse(runFreeze) >= FREEZE_EVERY_DAYS * 86400000;
      if (run > 0 && freezeReady && after <= today && qualifies(after)) {
        runFreeze = d;
      } else if (d !== today) {
        run = 0;
        runFreeze = null;
      }
    }
    best = Math.max(best, run);
  }

  const freezeUsedRecently = lastFreeze !== null &&
    Date.parse(today) - Date.parse(lastFreeze) < FREEZE_EVERY_DAYS * 86400000;
  return {
    kind,
    current,
    best: Math.max(best, current),
    last_date: lastDate,
    freezes_left: freezeUsedRecently ? 0 : 1,
  };
}

/** Ozzie's mood from last night and the last two days. */
export function mood(days: RingDay[], today: string): { mood: Mood; reason: string } {
  const byDate = new Map(days.map((day) => [day.date, day]));
  const now = byDate.get(today);
  const yesterday = byDate.get(addDays(today, -1));
  const before = byDate.get(addDays(today, -2));
  const sleep = now?.sleep_progress ?? null;

  if (sleep !== null && sleep < 0.85) return { mood: "sleepy", reason: "short_sleep" };
  if (allClosed(yesterday)) return { mood: "proud", reason: "all_rings" };
  if (closed(sleep) && closed(yesterday?.move_progress ?? null)) {
    return { mood: "energized", reason: "rested_and_active" };
  }
  const quiet = (day: RingDay | undefined) =>
    day !== undefined && day.move_progress !== null && day.move_progress < 0.5;
  if (quiet(yesterday) && quiet(before)) return { mood: "sluggish", reason: "quiet_days" };
  if (!now && !yesterday) return { mood: "content", reason: "no_data" };
  return { mood: "content", reason: "ordinary" };
}

/** The full game state for a user as of [now]. */
export function computeGame(rows: GameMetrics[], timeZone: string, now: number): GameState {
  const today = localDate(now, timeZone);
  const streakStart = addDays(today, -(STREAK_DAYS - 1));
  const from = addDays(today, -(SCORED_DAYS - 1));
  const days = scoreRings(rows, streakStart, today, timeZone);
  const scored = days.filter((day) => day.date >= from);
  const { mood: current, reason } = mood(days, today);
  return {
    from,
    rings: scored,
    events: scored.flatMap(pointEvents),
    streaks: (["any_goal", "step_goal", "sleep_window"] as const).map((kind) =>
      streak(kind, days, today)
    ),
    mood: current,
    mood_reason: reason,
  };
}
