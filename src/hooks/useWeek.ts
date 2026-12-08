import { useMemo, useSyncExternalStore } from "react";

import { useBody } from "@/hooks/useBody";
import { addDays } from "@/lib/dates";
import { dateKey } from "@/lib/format";
import { storageFailed, subscribeStorageError } from "@/lib/storage";
import { trendAt, trendSeries } from "@/lib/trend";
import { dayTotals, weekBudget } from "@/lib/week";
import { useNutritionStore } from "@/store/useNutritionStore";
import type { MealEntry } from "@/types/nutrition";

/** Data, ze kterých čte Dnes i Týden: součty dní, trend váhy a rozpočet týdne. */
export function useWeekData(meals: MealEntry[]) {
  const goals = useNutritionStore((state) => state.goals);
  const activity = useNutritionStore((state) => state.activity);
  const body = useBody();
  const today = dateKey(new Date());

  const totals = useMemo(() => dayTotals(meals), [meals]);
  const series = useMemo(() => trendSeries(body.weights), [body.weights]);
  const budget = useMemo(
    () => weekBudget({ today, totals, activity, baseKcal: goals.kcal, weightKg: body.weight }),
    [today, totals, activity, goals.kcal, body.weight],
  );
  const weighedToday = body.weights.some((entry) => entry.date === today);
  // trend od třetího vážení – do té doby je to jen šum
  const hasTrend = body.weights.length >= 3;
  const trendNow = series.length ? series[series.length - 1].trend : null;
  const trendWeekAgo = trendAt(series, addDays(today, -7));

  return { today, goals, activity, body, totals, series, budget, weighedToday, hasTrend, trendNow, trendWeekAgo };
}

/** Poslední zápis do úložiště selhal (plné úložiště). */
export const useStorageError = () => useSyncExternalStore(subscribeStorageError, storageFailed);
