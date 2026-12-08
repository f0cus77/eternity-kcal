// Týdenní review: pár čísel a jedna věta v hlasu appky. Čisté funkce – ověřené v scripts/calc.test.mjs.
import type { DayActivity } from "@/lib/activity";
import { addDays, parseKey, weekDays } from "@/lib/dates";
import { formatNumber, plural } from "@/lib/format";
import { trendAt, type TrendPoint } from "@/lib/trend";
import { dayGoal, type DayTotal } from "@/lib/week";

export interface WeekReview {
  monday: string;
  sunday: string;
  /** tento týden zatím (neděle večer) */
  partial: boolean;
  loggedDays: number;
  avgKcal: number | null;
  avgGoal: number | null;
  proteinDays: number;
  steps: number;
  /** změna trendu za týden; null, když trend v týdnu ještě není */
  trendDelta: number | null;
  verdict: string;
}

interface ReviewInput {
  monday: string;
  partial?: boolean;
  totals: Map<string, DayTotal>;
  activity: Record<string, DayActivity>;
  baseKcal: number;
  proteinGoal: number;
  weightKg: number | null;
  series: TrendPoint[];
}

/** Rozdíl, do kterého je týden „v suchu“ (kcal na den). */
const TOLERANCE = 50;

export function weekReview({ monday, partial = false, totals, activity, baseKcal, proteinGoal, weightKg, series }: ReviewInput): WeekReview {
  const days = weekDays(monday);
  const sunday = days[6];
  let kcal = 0;
  let goal = 0;
  let loggedDays = 0;
  let proteinDays = 0;
  let steps = 0;
  let overWeekend = 0;
  let overWeekday = 0;
  for (const key of days) {
    steps += activity[key]?.steps ?? 0;
    const total = totals.get(key);
    if (!total) continue;
    const target = dayGoal(baseKcal, activity[key], weightKg);
    loggedDays += 1;
    kcal += total.kcal;
    goal += target;
    if (total.protein >= proteinGoal) proteinDays += 1;
    const over = Math.max(0, total.kcal - target);
    if ([0, 6].includes(parseKey(key).getDay())) overWeekend += over; else overWeekday += over;
  }

  const start = trendAt(series, addDays(monday, -1)) ?? (series.find((point) => point.date >= monday)?.trend ?? null);
  const end = trendAt(series, sunday);
  // trend od 3. vážení, jinak je to jen šum
  const trendDelta = series.filter((point) => point.weight !== undefined && point.date <= sunday).length >= 3 && start !== null && end !== null ? end - start : null;

  const avgKcal = loggedDays ? kcal / loggedDays : null;
  const avgGoal = loggedDays ? goal / loggedDays : null;
  const verdict = pickVerdict({ loggedDays, avgKcal, avgGoal, proteinDays, trendDelta, weekendHeavy: overWeekend > overWeekday });

  return { monday, sunday, partial, loggedDays, avgKcal, avgGoal, proteinDays, steps, trendDelta, verdict };
}

function pickVerdict({ loggedDays, avgKcal, avgGoal, proteinDays, trendDelta, weekendHeavy }: { loggedDays: number; avgKcal: number | null; avgGoal: number | null; proteinDays: number; trendDelta: number | null; weekendHeavy: boolean }) {
  if (loggedDays < 4 || avgKcal === null || avgGoal === null) {
    return loggedDays === 0
      ? "Nic zapsaného. Z prázdného týdne se nic nevyčte."
      : `Zapsané jen ${loggedDays} ${plural(loggedDays, "den", "dny", "dní")} – z toho se nic nevyčte.`;
  }
  const over = avgKcal - avgGoal;
  if (over <= TOLERANCE) {
    return proteinDays >= 5
      ? `Týden v suchu. ${proteinDays}/7 dní bílkoviny. Klasika.`
      : `Kalorie sedí, bílkoviny jen ${proteinDays}/7 dní. Tam je rezerva.`;
  }
  if (trendDelta !== null && trendDelta < 0) {
    return weekendHeavy ? "Víkend ujel, trend stejně dolů. Pokračuj." : "Pár dní ujelo, trend stejně dolů. Pokračuj.";
  }
  return `Zprasený o ~${formatNumber(Math.round(over / 10) * 10, 0)} kcal denně. Tenhle týden se to srovná.`;
}

/** localStorage: ISO týden, jehož review už uživatel viděl (řádek na Dnes v pondělí pak zmizí). */
export const REVIEW_SEEN_KEY = "eternity:review-seen";
