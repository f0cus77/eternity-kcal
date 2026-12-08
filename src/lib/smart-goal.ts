// Chytrý cíl: odhad skutečného výdeje (TDEE) z toho, co jíš, a jak se hýbe trend váhy.
// Čisté funkce – ověřené v scripts/calc.test.mjs.
import { addDays, diffDays } from "@/lib/dates";
import type { LocalProfile, WeightEntry } from "@/lib/profile-storage";
import { trendAt, type TrendPoint } from "@/lib/trend";
import type { DayTotal } from "@/lib/week";

/**
 * Energie na 1 kg tělesné hmotnosti: ~7 700 kcal. Odhad – běžně užívané pravidlo (3 500 kcal/lb);
 * skutečná hodnota závisí na poměru tuku a svalů v úbytku (Hall 2008, Int J Obes 32:573).
 */
export const KCAL_PER_KG = 7700;
export const TDEE_WINDOW = 21;
export const MIN_LOGGED_DAYS = 14;
export const MIN_WEIGH_INS = 4;
/** Výchozí tempo, když chybí cílová váha s datem. */
export const DEFAULT_PACE = -0.5;
/** Max 1 % tělesné váhy týdně – rychlejší hubnutí bere i svaly. */
const MAX_PACE_SHARE = 0.01;
export const MIN_GOAL = 1200;
/** Doporučení ukážeme, jen když se od cíle liší aspoň o tolik. */
export const MIN_DIFFERENCE = 75;

const round10 = (value: number) => Math.round(value / 10) * 10;

/** TDEE = průměrný příjem − (změna trendu × 7 700) / dny. */
export const tdeeFrom = (avgIntake: number, deltaKg: number, days: number) => avgIntake - (deltaKg * KCAL_PER_KG) / days;

export type TdeeEstimate =
  | { status: "learning"; loggedDays: number; weighIns: number; needDays: number; needWeighIns: number }
  | { status: "ready"; tdee: number; avgIntake: number; deltaKg: number; days: number; loggedDays: number; weighIns: number };

/**
 * Okno = posledních 21 celých dní (dnešek je rozjedený, nepočítá se). Do průměru jen zapsané dny.
 * Změna trendu od konce dne před oknem do konce posledního dne okna (21 dní).
 */
export function estimateTdee(totals: Map<string, DayTotal>, weights: WeightEntry[], series: TrendPoint[], today: string): TdeeEstimate {
  const first = addDays(today, -TDEE_WINDOW);
  const last = addDays(today, -1);
  let intake = 0;
  let loggedDays = 0;
  for (let i = 0; i < TDEE_WINDOW; i += 1) {
    const day = totals.get(addDays(first, i));
    if (day) { intake += day.kcal; loggedDays += 1; }
  }
  const weighIns = weights.filter((entry) => entry.date >= first && entry.date <= last).length;
  const needDays = Math.max(0, MIN_LOGGED_DAYS - loggedDays);
  const needWeighIns = Math.max(0, MIN_WEIGH_INS - weighIns);

  const endTrend = trendAt(series, last);
  let startDate = addDays(first, -1);
  let startTrend = trendAt(series, startDate);
  if (startTrend === null && series.length) {
    // první vážení padlo do okna → měříme od něj
    const firstInWindow = series.find((point) => point.date >= first);
    if (firstInWindow) { startDate = firstInWindow.date; startTrend = firstInWindow.trend; }
  }
  const days = diffDays(startDate, last);
  if (needDays || needWeighIns || endTrend === null || startTrend === null || days < 7) {
    return { status: "learning", loggedDays, weighIns, needDays, needWeighIns: needWeighIns || (days < 7 && !needDays ? 1 : 0) };
  }
  const avgIntake = intake / loggedDays;
  const deltaKg = endTrend - startTrend;
  return { status: "ready", tdee: tdeeFrom(avgIntake, deltaKg, days), avgIntake, deltaKg, days, loggedDays, weighIns };
}

export interface Pace { kgPerWeek: number; source: "profile" | "default"; capped: boolean }

/** Tempo ke zvolenému cíli: z cílové váhy a data (max 1 % váhy týdně), jinak −0,5 kg/týden. */
export function targetPace(profile: LocalProfile | null, trendKg: number, today: string): Pace {
  const target = profile?.target_weight_kg;
  const date = profile?.target_date;
  if (!target || !date || date <= today) return { kgPerWeek: DEFAULT_PACE, source: "default", capped: false };
  const weeks = Math.max(1, diffDays(today, date) / 7);
  const need = (target - trendKg) / weeks;
  const cap = trendKg * MAX_PACE_SHARE;
  if (Math.abs(need) > cap) return { kgPerWeek: Math.sign(need) * cap, source: "profile", capped: true };
  return { kgPerWeek: need, source: "profile", capped: false };
}

/** Doporučený denní cíl = TDEE − deficit (kg/týden × 7 700 / 7), na desítky, min 1 200. */
export const recommendGoal = (tdee: number, kgPerWeek: number) =>
  Math.max(MIN_GOAL, round10(tdee + (kgPerWeek * KCAL_PER_KG) / 7));
