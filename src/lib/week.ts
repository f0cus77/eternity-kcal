// Týdenní rozpočet kalorií (Po–Ne). Čisté funkce – ověřené v scripts/calc.test.mjs.
import { activityBonus, type DayActivity } from "@/lib/activity";
import { diffDays, mondayOf, weekDays } from "@/lib/dates";
import type { MealEntry } from "@/types/nutrition";

export interface DayTotal { kcal: number; protein: number; meals: number }

/** Součty po dnech (jeden průchod přes všechna jídla). */
export function dayTotals(meals: MealEntry[]): Map<string, DayTotal> {
  const map = new Map<string, DayTotal>();
  for (const meal of meals) {
    const day = map.get(meal.date) ?? { kcal: 0, protein: 0, meals: 0 };
    day.kcal += meal.total.kcal || 0;
    day.protein += meal.total.protein || 0;
    day.meals += 1;
    map.set(meal.date, day);
  }
  return map;
}

/** Cíl dne = základní cíl + trénink a kroky toho dne. */
export const dayGoal = (baseKcal: number, activity: DayActivity | undefined, weightKg: number | null) =>
  baseKcal + activityBonus(activity, weightKg);

/** Spodní mez doporučení: 80 % základního cíle – kvůli sobotě se nehladoví. */
export const FLOOR_SHARE = 0.8;
export const WEEKDAY_LABELS = ["Po", "Út", "St", "Čt", "Pá", "So", "Ne"];

export type DayStatus = "past" | "unlogged" | "today" | "future";

export interface WeekDay {
  key: string;
  label: string;
  status: DayStatus;
  eaten: number;
  protein: number;
  goal: number;
}

export interface WeekBudget {
  monday: string;
  days: WeekDay[];
  /** součet cílů zapsaných minulých dní + dneška + budoucích dní */
  budget: number;
  /** snědeno v zapsaných dnech Po..dnes */
  eaten: number;
  remaining: number;
  /** dnešek a zbývající dny */
  daysLeft: number;
  /** doporučeno na den pro dnešek a zbývající dny (už s podlahou), zaokrouhleno na 10 */
  recommended: number;
  /** doporučení vyšlo pod podlahou – zbytek přebytku se rozloží až do dalšího týdne */
  floored: boolean;
  floor: number;
}

interface WeekInput {
  today: string;
  totals: Map<string, DayTotal>;
  activity: Record<string, DayActivity>;
  baseKcal: number;
  weightKg: number | null;
}

export function weekBudget({ today, totals, activity, baseKcal, weightKg }: WeekInput): WeekBudget {
  const monday = mondayOf(today);
  let budget = 0;
  let eaten = 0;
  const days: WeekDay[] = weekDays(monday).map((key, index) => {
    const total = totals.get(key);
    const goal = dayGoal(baseKcal, activity[key], weightKg);
    const offset = diffDays(today, key);
    // minulý den bez jediného zápisu = „nezapsáno“: nepočítá se do snědeno ani do rozpočtu,
    // jinak by vypadal jako ušetřený den a dělal falešnou rezervu
    const status: DayStatus = offset < 0 ? (total ? "past" : "unlogged") : offset === 0 ? "today" : "future";
    if (status !== "unlogged") budget += goal;
    if (status === "past" || status === "today") eaten += total?.kcal ?? 0;
    return { key, label: WEEKDAY_LABELS[index], status, eaten: total?.kcal ?? 0, protein: total?.protein ?? 0, goal };
  });

  const remaining = budget - eaten;
  const daysLeft = 7 - ((new Date(`${today}T12:00:00`).getDay() + 6) % 7);
  const eatenToday = totals.get(today)?.kcal ?? 0;
  const floor = Math.round(baseKcal * FLOOR_SHARE);
  const raw = (remaining + eatenToday) / daysLeft;
  const floored = raw < floor;
  return { monday, days, budget, eaten, remaining, daysLeft, recommended: Math.round((floored ? floor : raw) / 10) * 10, floored, floor };
}
