import { displayFoodName } from "@/lib/format";
import { generateId } from "@/lib/generate-id";
import type { CustomFood, FoodItem, Macros, MealEntry } from "@/types/nutrition";

export const EMPTY_MACROS: Macros = { kcal: 0, protein: 0, carbs: 0, fat: 0, fibre: 0, sugar: 0 };

export const sumMacros = (list: Macros[]): Macros => list.reduce((sum, m) => ({
  kcal: sum.kcal + (m.kcal || 0),
  protein: sum.protein + (m.protein || 0),
  carbs: sum.carbs + (m.carbs || 0),
  fat: sum.fat + (m.fat || 0),
  fibre: sum.fibre + (m.fibre || 0),
  sugar: sum.sugar + (m.sugar || 0),
}), { ...EMPTY_MACROS });

export const scaleMacros = (m: Macros, factor: number): Macros => ({
  kcal: Math.round(m.kcal * factor),
  protein: Math.round(m.protein * factor * 10) / 10,
  carbs: Math.round(m.carbs * factor * 10) / 10,
  fat: Math.round(m.fat * factor * 10) / 10,
  fibre: Math.round(m.fibre * factor * 10) / 10,
  sugar: Math.round(m.sugar * factor * 10) / 10,
});

/** Jednotný zdroj porce: uložené jídlo nebo naposledy zapsaná položka. */
export interface PortionSource {
  key: string;
  name: string;
  unit: "grams" | "serving";
  /** grams: hodnoty `per` platí pro baseGrams; serving: `per` je jedna porce o servingGrams */
  baseGrams: number;
  per: Macros;
  defaultAmount: number;
  maxServings?: number;
  servingLabel?: string;
  /** jen u unit "grams": "ml" = množství a baseGrams jsou v mililitrech (hodnoty na 100 ml) */
  measure?: "ml";
}

export const sourceFromFood = (food: CustomFood): PortionSource => {
  const base = food.servingGrams || 100;
  return food.unit === "serving"
    ? { key: `food:${food.id}`, name: displayFoodName(food.name), unit: "serving", baseGrams: base, per: food.macrosPerServing, defaultAmount: food.servingLabel === "ks" ? 2 : 1, maxServings: food.maxServings || 4, servingLabel: food.servingLabel ?? "odměrka" }
    : { key: `food:${food.id}`, name: displayFoodName(food.name), unit: "grams", baseGrams: base, per: food.macrosPerServing, defaultAmount: base };
};

export const sourceFromItem = (item: FoodItem): PortionSource => {
  if (item.ml && item.ml > 0) {
    const n = displayFoodName(item.name);
    const m: Macros = { kcal: item.kcal, protein: item.protein, carbs: item.carbs, fat: item.fat, fibre: item.fibre, sugar: item.sugar };
    return { key: `item:${n.toLocaleLowerCase("cs-CZ")}`, name: n, unit: "grams", measure: "ml", baseGrams: item.ml, per: m, defaultAmount: item.ml };
  }
  const grams = item.grams && item.grams > 0 ? item.grams : 0;
  const macros: Macros = { kcal: item.kcal, protein: item.protein, carbs: item.carbs, fat: item.fat, fibre: item.fibre, sugar: item.sugar };
  const name = displayFoodName(item.name);
  return grams
    ? { key: `item:${name.toLocaleLowerCase("cs-CZ")}`, name, unit: "grams", baseGrams: grams, per: macros, defaultAmount: grams }
    : { key: `item:${name.toLocaleLowerCase("cs-CZ")}`, name, unit: "serving", baseGrams: 0, per: macros, defaultAmount: 1, maxServings: 4, servingLabel: "porce" };
};

export const macrosFor = (source: PortionSource, amount: number): Macros =>
  scaleMacros(source.per, source.unit === "grams" ? amount / Math.max(1, source.baseGrams) : amount);

export const gramsFor = (source: PortionSource, amount: number) =>
  source.unit === "grams" ? Math.round(amount) : Math.round(source.baseGrams * amount) || undefined;

export const itemFrom = (source: PortionSource, amount: number): FoodItem => ({
  id: generateId(),
  name: source.name,
  ...(source.unit === "grams" && source.measure === "ml" ? { ml: Math.round(amount * 10) / 10 } : { grams: gramsFor(source, amount) }),
  ...macrosFor(source, amount),
});

export const mealFromItems = (items: FoodItem[], date: string, comment = ""): MealEntry => ({
  id: generateId(),
  timestamp: Date.now(),
  date,
  items,
  total: sumMacros(items),
  comment,
});

/** Naposledy zapsané položky (nejnovější první, bez duplicit) doplněné o uložená jídla. */
export const quickSources = (meals: MealEntry[], foods: CustomFood[], limit = 4): PortionSource[] => {
  const seen = new Set<string>();
  const result: PortionSource[] = [];
  const push = (source: PortionSource) => {
    const id = source.name.toLocaleLowerCase("cs-CZ");
    if (seen.has(id) || result.length >= limit) return;
    seen.add(id);
    result.push(source);
  };
  [...meals].sort((a, b) => b.timestamp - a.timestamp).forEach((meal) => meal.items.forEach((item) => push(sourceFromItem(item))));
  foods.forEach((food) => push(sourceFromFood(food)));
  return result;
};
