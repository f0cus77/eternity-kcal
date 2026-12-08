export interface LocalProfile {
  weight_kg: number;
  target_weight_kg: number;
  target_date: string;
  goal: string;
  created_at: string;
  tdee: number;
  daily_calorie_goal: number;
}

const KEY = "kalorie:profile:v2";
const WEIGHT_KEY = "eternity:weights:v1";

export interface WeightEntry {
  date: string;
  weight_kg: number;
}

const dateKey = (date: Date) => `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, "0")}-${String(date.getDate()).padStart(2, "0")}`;

/** Profil, nebo null, když ho uživatel ještě nevyplnil. Nic se nedopisuje natvrdo. */
export function readProfile(): LocalProfile | null {
  try {
    const raw = localStorage.getItem(KEY);
    return raw ? JSON.parse(raw) : null;
  } catch {
    return null;
  }
}

export function writeProfile(profile: LocalProfile) {
  try { localStorage.setItem(KEY, JSON.stringify(profile)); } catch { /* plné úložiště */ }
}

export function readWeightLog(): WeightEntry[] {
  try {
    const raw = localStorage.getItem(WEIGHT_KEY);
    const parsed = raw ? JSON.parse(raw) : [];
    return Array.isArray(parsed) ? parsed : [];
  } catch {
    return [];
  }
}

export function recordWeight(weight_kg: number, date = new Date()) {
  const key = dateKey(date);
  const entries = readWeightLog().filter((entry) => entry.date !== key);
  entries.push({ date: key, weight_kg });
  try { localStorage.setItem(WEIGHT_KEY, JSON.stringify(entries.sort((a, b) => a.date.localeCompare(b.date)))); } catch { /* plné úložiště */ }
}

/** Poslední zapsaná váha, jinak výchozí váha z profilu. */
export function currentWeight(): number | null {
  const log = readWeightLog();
  if (log.length) return log[log.length - 1].weight_kg;
  return readProfile()?.weight_kg ?? null;
}
