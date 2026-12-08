import { kv, safeSet } from "@/lib/storage";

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

// změny váhy a profilu se ohlásí všem obrazovkám (Dnes i Týden čtou stejná data)
const listeners = new Set<() => void>();
let revision = 0;
const emit = () => { revision += 1; listeners.forEach((listener) => listener()); };
export const bodyRevision = () => revision;
export function subscribeBody(listener: () => void) {
  listeners.add(listener);
  return () => { listeners.delete(listener); };
}

/** Profil, nebo null, když ho uživatel ještě nevyplnil. Nic se nedopisuje natvrdo. */
export function readProfile(): LocalProfile | null {
  try {
    const raw = kv.getItem(KEY);
    return raw ? JSON.parse(raw) : null;
  } catch {
    return null;
  }
}

export function writeProfile(profile: LocalProfile): boolean {
  const ok = safeSet(KEY, JSON.stringify(profile));
  emit();
  return ok;
}

export function readWeightLog(): WeightEntry[] {
  try {
    const raw = kv.getItem(WEIGHT_KEY);
    const parsed = raw ? JSON.parse(raw) : [];
    return Array.isArray(parsed) ? parsed : [];
  } catch {
    return [];
  }
}

/** Zapíše váhu dne. Vrací false, když se nepodařilo uložit (plné úložiště). */
export function recordWeight(weight_kg: number, date = new Date()): boolean {
  const key = dateKey(date);
  const entries = readWeightLog().filter((entry) => entry.date !== key);
  entries.push({ date: key, weight_kg });
  const ok = safeSet(WEIGHT_KEY, JSON.stringify(entries.sort((a, b) => a.date.localeCompare(b.date))));
  if (ok) emit();
  return ok;
}

/** Poslední zapsaná váha, jinak výchozí váha z profilu. */
export function currentWeight(): number | null {
  const log = readWeightLog();
  if (log.length) return log[log.length - 1].weight_kg;
  return readProfile()?.weight_kg ?? null;
}
