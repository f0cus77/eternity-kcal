import { create } from "zustand";
import { createJSONStorage, persist } from "zustand/middleware";
import { MealEntry, CustomFood, DailyGoals } from "@/types/nutrition";
import { normalizeActivity, type DayActivity } from "@/lib/activity";
import { kv, safeSet } from "@/lib/storage";

interface NutritionState {
  meals: MealEntry[];
  customFoods: CustomFood[];
  goals: DailyGoals;
  aiSuggestionsEnabled: boolean;
  /** trénink a kroky po dnech (YYYY-MM-DD) */
  activity: Record<string, DayActivity>;
  toggleStrength: (date: string) => void;
  /** skutečný počet kroků dne (0 = nic navíc) */
  setSteps: (date: string, steps: number) => void;

  addMeal: (meal: MealEntry) => void;
  removeMeal: (id: string) => void;
  addCustomFood: (food: CustomFood) => void;
  removeCustomFood: (id: string) => void;
  updateCustomFood: (food: CustomFood) => void;
  updateGoals: (goals: DailyGoals) => void;
  setAiSuggestions: (enabled: boolean) => void;
}

const DEFAULT_FOODS: CustomFood[] = [
  {
    id: "preset-chicken-breast-raw-cz",
    name: "Kuřecí prsa, syrová",
    macrosPerServing: { kcal: 102, protein: 22.8, carbs: 0, fat: 1.2, fibre: 0, sugar: 0 },
    unit: "grams",
    servingGrams: 100,
    source: "Česká databáze složení potravin",
    locked: true,
  },
  {
    id: "preset-protein-33g",
    name: "Protein, 1 odměrka",
    macrosPerServing: { kcal: 125, protein: 24.4, carbs: 1.8, fat: 2, fibre: 1, sugar: 1.4 },
    unit: "serving",
    servingGrams: 33,
    maxServings: 3,
    source: "Hodnoty z etikety",
    locked: true,
  },
  {
    // vejce M (53–63 g se skořápkou), jedlý podíl 0,89 → ≈ 52 g; na 100 g: 138 kcal, 12,5 g B, 1,3 g S, 9,2 g T (NutriDatabáze 0078)
    id: "preset-egg-m-cz",
    name: "Vejce M",
    macrosPerServing: { kcal: 72, protein: 6.5, carbs: 0.7, fat: 4.8, fibre: 0, sugar: 0.2 },
    unit: "serving",
    servingGrams: 52,
    maxServings: 6,
    servingLabel: "ks",
    source: "Česká databáze složení potravin (NutriDatabáze)",
    locked: true,
  },
];

const withDefaultFoods = (foods: CustomFood[] = []) => [
  ...DEFAULT_FOODS.filter((preset) => !foods.some((food) => food.id === preset.id)),
  ...foods,
];

export const useNutritionStore = create<NutritionState>()(
  persist(
    (set) => ({
      meals: [],
      customFoods: DEFAULT_FOODS,
      goals: { kcal: 2250, protein: 140, carbs: 265, fat: 70, fibre: 30, sugar: 50 },
      aiSuggestionsEnabled: true,
      activity: {},

      toggleStrength: (date) => set((s) => ({ activity: { ...s.activity, [date]: { ...s.activity[date], strength: !s.activity[date]?.strength } } })),
      setSteps: (date, steps) => set((s) => ({ activity: { ...s.activity, [date]: { ...s.activity[date], steps: Math.max(0, Math.round(steps)) } } })),
      addMeal: (meal) => set((s) => ({ meals: [...s.meals.filter((entry) => entry.id !== meal.id), meal] })),
      removeMeal: (id) => set((s) => ({ meals: s.meals.filter((m) => m.id !== id) })),
      addCustomFood: (food) => set((s) => ({ customFoods: [...s.customFoods, food] })),
      removeCustomFood: (id) => set((s) => ({ customFoods: s.customFoods.filter((f) => f.id !== id) })),
      updateCustomFood: (food) =>
        set((s) => ({ customFoods: s.customFoods.map((f) => (f.id === food.id ? food : f)) })),
      updateGoals: (goals) => set({ goals }),
      setAiSuggestions: (enabled) => set({ aiSuggestionsEnabled: enabled }),
    }),
    {
      name: "kalorie-personal-v1",
      // localStorage (v demu paměť); zápis do plného úložiště nevyhodí výjimku, appka ukáže hlášku
      storage: createJSONStorage(() => ({ getItem: (key) => kv.getItem(key), setItem: (key, value) => { safeSet(key, value); }, removeItem: (key) => kv.removeItem(key) })),
      // v3: kroky z boolean (přepínač 10 000) na skutečný počet – true → 10 000, jinak 0
      version: 3,
      migrate: (persisted) => {
        const state = (persisted || {}) as NutritionState;
        return { ...state, customFoods: withDefaultFoods(state.customFoods), activity: normalizeActivity(state.activity) };
      },
      merge: (persisted, current) => {
        const saved = (persisted || {}) as Partial<NutritionState>;
        return { ...current, ...saved, customFoods: withDefaultFoods(saved.customFoods), activity: normalizeActivity(saved.activity) };
      },
    }
  )
);
