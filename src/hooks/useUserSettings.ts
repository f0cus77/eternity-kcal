import { useCallback, useMemo, useState } from "react";
import { useNutritionStore } from "@/store/useNutritionStore";
import type { DailyGoals } from "@/types/nutrition";

export interface TrackingPrefs {
  track_fibre: boolean;
  track_sugar: boolean;
  track_fat: boolean;
  track_carbs: boolean;
}

const TRACKING_KEY = "kalorie:tracking:v2";
const defaults: TrackingPrefs = { track_fibre: false, track_sugar: false, track_fat: true, track_carbs: true };

const readTracking = (): TrackingPrefs => {
  try {
    const stored = localStorage.getItem(TRACKING_KEY);
    return stored ? { ...defaults, ...JSON.parse(stored) } : defaults;
  } catch {
    return defaults;
  }
};

export function useUserSettings() {
  const goals = useNutritionStore((state) => state.goals);
  const updateStoreGoals = useNutritionStore((state) => state.updateGoals);
  const [tracking, setTracking] = useState<TrackingPrefs>(readTracking);
  const settings = useMemo(() => ({ goals, tracking }), [goals, tracking]);

  const updateGoals = useCallback(async (next: DailyGoals) => updateStoreGoals(next), [updateStoreGoals]);
  const updateTracking = useCallback(async (next: TrackingPrefs) => {
    setTracking(next);
    localStorage.setItem(TRACKING_KEY, JSON.stringify(next));
  }, []);

  return { settings, loading: false, updateGoals, updateTracking };
}
