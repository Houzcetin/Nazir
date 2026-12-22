import { addDays } from "./dates.ts";
import {
  computeGame,
  type GameMetrics,
  localClockMinutes,
  mood,
  pointEvents,
  type RingDay,
  SCORED_DAYS,
  scoreRings,
  streak,
} from "./game.ts";
import { assert, assertEquals } from "./test_helpers.ts";

const TZ = "Europe/Istanbul"; // UTC+3 all year
const TODAY = "2026-12-03";

function row(date: string, values: Partial<GameMetrics> = {}): GameMetrics {
  return {
    date,
    sleep_minutes: null,
    steps: null,
    active_zone_min: null,
    bedtime: null,
    ...values,
  };
}

/** The bedtime that starts the night ending on [date], at local [clock] ("HH:MM"). */
function bedtime(date: string, clock: string): string {
  const evening = Number(clock.slice(0, 2)) >= 12;
  return new Date(`${evening ? addDays(date, -1) : date}T${clock}:00+03:00`).toISOString();
}

function day(date: string, sleep: number | null, move: number | null, windDown: number | null) {
  return {
    date,
    sleep_progress: sleep,
    move_progress: move,
    wind_down_progress: windDown,
    sleep_goal_min: 420,
    step_goal: 7000,
    bedtime_target: "23:30",
    points: 0,
  } satisfies RingDay;
}

Deno.test("local clock minutes follow the user's time zone", () => {
  assertEquals(localClockMinutes("2026-12-02T20:15:00Z", TZ), 23 * 60 + 15);
  assertEquals(localClockMinutes("2026-12-02T22:40:00Z", TZ), 1 * 60 + 40);
});

Deno.test("without a usual, rings use the default goals", () => {
  const [ring] = scoreRings(
    [row(TODAY, { sleep_minutes: 420, steps: 3500 })],
    TODAY,
    TODAY,
    TZ,
  );
  assertEquals(ring, {
    date: TODAY,
    sleep_progress: 1,
    move_progress: 0.5,
    wind_down_progress: null,
    sleep_goal_min: 420,
    step_goal: 7000,
    bedtime_target: "23:30",
    points: 45,
  });
});

Deno.test("goals follow the previous 28 days", () => {
  const rows: GameMetrics[] = [];
  for (let back = 28; back >= 1; back--) {
    const date = addDays(TODAY, -back);
    rows.push(row(date, { sleep_minutes: 500, steps: 10000, bedtime: bedtime(date, "00:30") }));
  }
  rows.push(row(TODAY, { sleep_minutes: 400, steps: 5250, bedtime: bedtime(TODAY, "00:30") }));
  rows.push(row(addDays(TODAY, 1), { bedtime: bedtime(addDays(TODAY, 1), "01:30") }));
  const [ring] = scoreRings(rows, TODAY, TODAY, TZ);
  // Sleep goal is capped at 8 hours; steps goal is the usual plus 5 percent.
  assertEquals(ring.sleep_goal_min, 480);
  assertEquals(ring.sleep_progress, 0.833);
  assertEquals(ring.step_goal, 10500);
  assertEquals(ring.move_progress, 0.5);
  // Usual bedtime 00:30; 01:30 is 60 minutes late: 30 minutes of grace, then half faded.
  assertEquals(ring.bedtime_target, "00:30");
  assertEquals(ring.wind_down_progress, 0.5);
});

Deno.test("a short usual sleep still aims for seven hours", () => {
  const rows = Array.from(
    { length: 10 },
    (_, i) => row(addDays(TODAY, -(i + 1)), { sleep_minutes: 330 }),
  );
  const [ring] = scoreRings([...rows, row(TODAY, { sleep_minutes: 330 })], TODAY, TODAY, TZ);
  assertEquals(ring.sleep_goal_min, 420);
  assertEquals(ring.sleep_progress, 0.786);
});

Deno.test("active-zone minutes close Move for people who cycle or swim", () => {
  const [ring] = scoreRings([row(TODAY, { steps: 1200, active_zone_min: 25 })], TODAY, TODAY, TZ);
  assertEquals(ring.move_progress, 1);
});

Deno.test("an on-time bedtime closes Wind-down within the grace period", () => {
  const rows = [row(addDays(TODAY, 1), { bedtime: bedtime(addDays(TODAY, 1), "23:55") })];
  const [ring] = scoreRings(rows, TODAY, TODAY, TZ);
  assertEquals(ring.wind_down_progress, 1);
});

Deno.test("all three rings add the bonus and make 100 points", () => {
  const full = day(TODAY, 1, 1, 1);
  assertEquals(pointEvents(full).map((event) => [event.rule_id, event.points]), [
    ["sleep_ring", 30],
    ["move_ring", 30],
    ["wind_down_ring", 20],
    ["all_rings", 20],
  ]);
  assertEquals(pointEvents(day(TODAY, 0.5, 0, null)).map((event) => event.points), [15]);
});

function days(pattern: string): RingDay[] {
  // One letter per day, oldest first, ending today: Q qualifies, X misses, . has no data.
  return [...pattern].map((letter, index) => {
    const date = addDays(TODAY, index - (pattern.length - 1));
    return letter === "Q"
      ? day(date, 1, 0.4, null)
      : day(date, letter === "X" ? 0.5 : null, null, null);
  });
}

Deno.test("streaks count up to today and an unfinished today does not break them", () => {
  assertEquals(streak("any_goal", days("XQQQQQ"), TODAY).current, 5);
  const waiting = streak("any_goal", days("XQQQQX"), TODAY);
  assertEquals([waiting.current, waiting.last_date], [4, addDays(TODAY, -1)]);
});

Deno.test("one missed day a week is forgiven by a freeze", () => {
  const frozen = streak("any_goal", days("QQXQQ"), TODAY);
  assertEquals([frozen.current, frozen.freezes_left], [4, 0]);
  // A second miss within seven days ends the streak.
  assertEquals(streak("any_goal", days("QQXQXQQ"), TODAY).current, 3);
  // Two misses in a row are never forgiven.
  assertEquals(streak("any_goal", days("QQXXQQ"), TODAY).current, 2);
  assertEquals(streak("any_goal", days("QQQQQ"), TODAY).freezes_left, 1);
});

Deno.test("best keeps the longest run in the window", () => {
  const result = streak("any_goal", days("QQQQQQXXQQ"), TODAY);
  assertEquals([result.current, result.best], [2, 6]);
  assertEquals(streak("step_goal", days("QQQ"), TODAY).current, 0);
});

Deno.test("mood follows last night and the last two days", () => {
  const y = addDays(TODAY, -1);
  const b = addDays(TODAY, -2);
  assertEquals(mood([day(TODAY, 0.7, null, null)], TODAY).mood, "sleepy");
  assertEquals(mood([day(y, 1, 1, 1), day(TODAY, 0.9, null, null)], TODAY).mood, "proud");
  assertEquals(mood([day(y, 0.9, 1, 0), day(TODAY, 1, null, null)], TODAY).mood, "energized");
  assertEquals(
    mood([day(b, 1, 0.3, null), day(y, 1, 0.2, null), day(TODAY, 0.95, null, null)], TODAY),
    { mood: "sluggish", reason: "quiet_days" },
  );
  assertEquals(mood([], TODAY), { mood: "content", reason: "no_data" });
  assertEquals(mood([day(TODAY, 0.9, 0.6, null)], TODAY), { mood: "content", reason: "ordinary" });
});

Deno.test("computeGame scores the last 35 days and every streak kind", () => {
  const rows = Array.from(
    { length: 40 },
    (_, i) => row(addDays(TODAY, -i), { sleep_minutes: 450, steps: 8000 }),
  );
  const now = Date.parse(`${TODAY}T09:00:00+03:00`);
  const game = computeGame(rows, TZ, now);
  assertEquals(game.from, addDays(TODAY, -(SCORED_DAYS - 1)));
  assertEquals(game.rings.length, SCORED_DAYS);
  assertEquals(game.rings.at(-1)!.date, TODAY);
  assert(game.events.every((event) => event.date >= game.from && event.points > 0));
  assertEquals(game.streaks.map((s) => s.kind), ["any_goal", "step_goal", "sleep_window"]);
  assertEquals(game.streaks[0].current, 40);
  assertEquals(game.mood, "content");
});
