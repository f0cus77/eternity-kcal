// Ukázkové stavy pro screenshoty a kontrolu: ?demo=empty|one|typical|heavy.
// Data žijí jen v paměti (lib/storage.ts), do localStorage uživatele se nic nezapíše.
// Čísla jsou vygenerovaná pseudonáhodně s pevným semínkem – nejsou to ničí skutečná data.
import { dateKey } from "@/lib/format";

export type DemoMode = "empty" | "one" | "typical" | "heavy";
const MODES: DemoMode[] = ["empty", "one", "typical", "heavy"];

export function demoMode(): DemoMode | null {
  if (typeof location === "undefined") return null;
  const value = new URLSearchParams(location.search).get("demo");
  return MODES.includes(value as DemoMode) ? (value as DemoMode) : null;
}

const NUTRITION_KEY = "kalorie-personal-v1";
const WEIGHT_KEY = "eternity:weights:v1";
const PROFILE_KEY = "kalorie:profile:v2";

// mulberry32 – deterministický generátor, ať jsou screenshoty pokaždé stejné
function rng(seed: number) {
  let a = seed;
  return () => {
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

const FOODS = [
  { name: "Vejce a žitný chléb", kcal: 420, protein: 30, carbs: 37, fat: 18 },
  { name: "Kuřecí prsa, rýže, zelenina", kcal: 640, protein: 55, carbs: 72, fat: 12 },
  { name: "Protein a banán", kcal: 310, protein: 26, carbs: 36, fat: 5 },
  { name: "Tvaroh s ovocem", kcal: 280, protein: 32, carbs: 26, fat: 4 },
  { name: "Hovězí guláš, knedlík", kcal: 780, protein: 38, carbs: 84, fat: 30 },
  { name: "Ovesná kaše s whey", kcal: 450, protein: 34, carbs: 58, fat: 9 },
  { name: "Losos, brambory", kcal: 690, protein: 42, carbs: 55, fat: 31 },
  { name: "Reese's košíčky", kcal: 210, protein: 5, carbs: 24, fat: 12 },
];

const daysAgo = (n: number) => { const d = new Date(); d.setHours(12, 0, 0, 0); d.setDate(d.getDate() - n); return d; };

function meal(date: Date, index: number, food: (typeof FOODS)[number], scale: number) {
  const m = (v: number) => Math.round(v * scale * 10) / 10;
  const total = { kcal: Math.round(food.kcal * scale), protein: m(food.protein), carbs: m(food.carbs), fat: m(food.fat), fibre: 0, sugar: 0 };
  const timestamp = new Date(date).setHours(8 + index * 4, 10 + index * 7, 0, 0);
  const id = `demo-${dateKey(date)}-${index}`;
  return { id, timestamp, date: dateKey(date), items: [{ id: `${id}-i`, name: food.name, ...total }], total, comment: "" };
}

function build(mode: DemoMode) {
  const random = rng(mode === "heavy" ? 7 : 3);
  const meals: ReturnType<typeof meal>[] = [];
  const weights: { date: string; weight_kg: number }[] = [];
  const activity: Record<string, { strength: boolean; steps: number }> = {};
  let profile: Record<string, unknown> | null = null;

  if (mode === "one") {
    meals.push(meal(daysAgo(0), 0, FOODS[0], 1));
    weights.push({ date: dateKey(daysAgo(0)), weight_kg: 84.6 });
  }

  if (mode === "typical" || mode === "heavy") {
    const mealDays = mode === "heavy" ? 120 : 26;
    const weighDays = mode === "heavy" ? 200 : 30;
    const skipped = new Set(mode === "heavy" ? [] : [4, 11, 17, 22]);
    for (let n = mealDays; n >= 0; n -= 1) {
      if (skipped.has(n) || (mode === "heavy" && random() < 0.08)) continue;
      const date = daysAgo(n);
      const weekend = [0, 6].includes(date.getDay());
      const count = n === 0 ? 2 : 3 + (random() < 0.4 ? 1 : 0);
      for (let i = 0; i < count; i += 1) {
        const food = FOODS[Math.floor(random() * (weekend ? FOODS.length : FOODS.length - 1))];
        meals.push(meal(date, i, food, 1.05 + random() * 0.6));
      }
      activity[dateKey(date)] = { strength: [1, 3, 5].includes(date.getDay()), steps: Math.round((3000 + random() * 11000) / 500) * 500 };
    }
    // váha: pomalý pokles ~0,45 kg/týden + denní šum ±0,5 kg (voda, sůl)
    const start = mode === "heavy" ? 92.4 : 85.6;
    for (let n = weighDays; n >= 0; n -= 1) {
      // typical: dnes ještě nezvážený (ranní čip); heavy: zvážený
      if (n === 0 ? mode === "typical" : random() < 0.22) continue;
      const weight = start - (weighDays - n) * 0.064 + (random() - 0.5) * 1.0;
      weights.push({ date: dateKey(daysAgo(n)), weight_kg: Math.round(weight * 10) / 10 });
    }
    const target = daysAgo(-7 * 20);
    profile = { weight_kg: start, target_weight_kg: 80, target_date: dateKey(target), goal: "lose_weight", created_at: daysAgo(weighDays).toISOString(), tdee: 2600, daily_calorie_goal: 2250 };
  }

  return { meals, weights, activity, profile };
}

/** Obsah paměťového úložiště pro daný demo stav. */
export function demoSeed(mode: DemoMode): Record<string, string> {
  if (mode === "empty") return {};
  const { meals, weights, activity, profile } = build(mode);
  const seed: Record<string, string> = {
    [NUTRITION_KEY]: JSON.stringify({ state: { meals, activity, goals: { kcal: 2250, protein: 140, carbs: 265, fat: 70, fibre: 30, sugar: 50 }, aiSuggestionsEnabled: true }, version: 3 }),
    [WEIGHT_KEY]: JSON.stringify(weights),
  };
  if (profile) seed[PROFILE_KEY] = JSON.stringify(profile);
  return seed;
}
