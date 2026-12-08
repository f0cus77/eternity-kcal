export interface Macros {
  kcal: number;
  protein: number;
  carbs: number;
  fat: number;
  fibre: number;
  sugar: number;
}

export interface FoodItem extends Macros {
  id: string;
  name: string;
  grams?: number;
  /** objem v ml u položek s hodnotami na 100 ml (pak grams chybí) */
  ml?: number;
}

export interface MealEntry {
  id: string;
  timestamp: number;
  date: string; // YYYY-MM-DD
  items: FoodItem[];
  total: Macros;
  comment: string;
  imageUrl?: string;
}

export interface CustomFood {
  id: string;
  name: string;
  macrosPerServing: Macros;
  unit?: "grams" | "serving";
  servingGrams?: number;
  maxServings?: number;
  /** jednotka porce v textu (výchozí „odměrka“); „ks“ = kusy bez ×, krok po celých */
  servingLabel?: string;
  source?: string;
  locked?: boolean;
}

export interface DailyGoals extends Macros {}

export interface AnalysisResponse {
  items: FoodItem[];
  total: Macros;
  comment: string;
}

export interface DaySummary {
  date: string;
  meals: MealEntry[];
  totals: Macros;
}
