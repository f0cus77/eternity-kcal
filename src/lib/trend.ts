// Trend váhy podle The Hacker's Diet (John Walker): exponenciálně vyhlazený průměr, který ignoruje
// denní výkyvy vody a soli. Čisté funkce bez úložiště – ověřené v scripts/calc.test.mjs.
import { addDays, diffDays } from "@/lib/dates";
import type { WeightEntry } from "@/lib/profile-storage";

/** Vyhlazení 10 % za den (Hacker's Diet používá 0,1). */
export const TREND_ALPHA = 0.1;
/** Okno pro tempo: sklon trendu za posledních 14 dní. */
export const PACE_DAYS = 14;
/** Tempo ukážeme, až trend pokrývá aspoň týden. */
const PACE_MIN_DAYS = 7;

export interface TrendPoint {
  date: string;
  trend: number;
  /** skutečné vážení toho dne (ve dnech mezi váženími chybí) */
  weight?: number;
}

/**
 * Trend po dnech od prvního do posledního vážení. Dny mezi váženími dostanou lineárně
 * dopočtenou váhu, ať mezera v zápisech nezpůsobí skok trendu.
 */
export function trendSeries(entries: WeightEntry[], alpha = TREND_ALPHA): TrendPoint[] {
  const byDate = new Map<string, number>();
  for (const entry of entries) if (entry && entry.weight_kg > 0) byDate.set(entry.date, entry.weight_kg);
  const sorted = [...byDate.entries()].sort((a, b) => a[0].localeCompare(b[0]));
  if (!sorted.length) return [];

  const out: TrendPoint[] = [{ date: sorted[0][0], trend: sorted[0][1], weight: sorted[0][1] }];
  let trend = sorted[0][1];
  for (let i = 1; i < sorted.length; i += 1) {
    const [prevDate, prevWeight] = sorted[i - 1];
    const [date, weight] = sorted[i];
    const gap = diffDays(prevDate, date);
    for (let k = 1; k <= gap; k += 1) {
      const value = prevWeight + ((weight - prevWeight) * k) / gap;
      trend += alpha * (value - trend);
      out.push(k === gap ? { date, trend, weight } : { date: addDays(prevDate, k), trend });
    }
  }
  return out;
}

/** Trend k danému dni: poslední známá hodnota do toho dne včetně. Před prvním vážením null. */
export function trendAt(series: TrendPoint[], date: string): number | null {
  if (!series.length || date < series[0].date) return null;
  let lo = 0;
  let hi = series.length - 1;
  while (lo < hi) {
    const mid = (lo + hi + 1) >> 1;
    if (series[mid].date <= date) lo = mid; else hi = mid - 1;
  }
  return series[lo].trend;
}

/** Sklon trendu (lineární regrese) za posledních `days` dní v kg/týden. Málo dat → null. */
export function trendPace(series: TrendPoint[], days = PACE_DAYS): number | null {
  if (series.length < 2) return null;
  const last = series[series.length - 1].date;
  const window = series.filter((point) => diffDays(point.date, last) < days);
  if (window.length < PACE_MIN_DAYS) return null;
  const xs = window.map((point) => diffDays(window[0].date, point.date));
  const ys = window.map((point) => point.trend);
  const n = xs.length;
  const mx = xs.reduce((a, b) => a + b, 0) / n;
  const my = ys.reduce((a, b) => a + b, 0) / n;
  let num = 0;
  let den = 0;
  for (let i = 0; i < n; i += 1) { num += (xs[i] - mx) * (ys[i] - my); den += (xs[i] - mx) ** 2; }
  return den ? (num / den) * 7 : null;
}

export type TargetEstimate =
  | { kind: "reached" }
  | { kind: "date"; date: string; weeks: number }
  | { kind: "off" }
  | { kind: "unknown" };

/** Kdy trend dojde k cílové váze, když tempo vydrží. */
export function estimateTarget(trend: number, pace: number | null, target: number | undefined | null, from: string): TargetEstimate {
  if (!target) return { kind: "unknown" };
  const gap = target - trend;
  if (Math.abs(gap) < 0.2) return { kind: "reached" };
  if (pace === null) return { kind: "unknown" };
  if (Math.sign(pace) !== Math.sign(gap) || Math.abs(pace) < 0.05) return { kind: "off" };
  const weeks = Math.abs(gap) / Math.abs(pace);
  // víc než 5 let = tímhle tempem prakticky nevychází
  if (weeks > 260) return { kind: "off" };
  return { kind: "date", date: addDays(from, Math.round(weeks * 7)), weeks };
}
