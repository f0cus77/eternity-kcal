// Počítání s daty jako s klíči YYYY-MM-DD (místní čas, poledne – žádné posuny přes letní čas).
import { dateKey } from "@/lib/format";

export const parseKey = (key: string) => new Date(`${key}T12:00:00`);
export const addDays = (key: string, days: number) => { const d = parseKey(key); d.setDate(d.getDate() + days); return dateKey(d); };
export const diffDays = (from: string, to: string) => Math.round((parseKey(to).getTime() - parseKey(from).getTime()) / 86400000);
/** Pondělí týdne, do kterého den patří. */
export const mondayOf = (key: string) => addDays(key, -((parseKey(key).getDay() + 6) % 7));
/** Po–Ne daného týdne. */
export const weekDays = (monday: string) => Array.from({ length: 7 }, (_, i) => addDays(monday, i));

/** ISO týden jako „2026-W49“ (pro příznak, že review týdne už bylo vidět). */
export function isoWeek(key: string) {
  const d = parseKey(key);
  const thursday = new Date(d);
  thursday.setDate(d.getDate() + 3 - ((d.getDay() + 6) % 7));
  const yearStart = new Date(thursday.getFullYear(), 0, 4);
  const week = 1 + Math.round(((thursday.getTime() - yearStart.getTime()) / 86400000 - 3 + ((yearStart.getDay() + 6) % 7)) / 7);
  return `${thursday.getFullYear()}-W${String(week).padStart(2, "0")}`;
}

export const shortDate = (key: string) => parseKey(key).toLocaleDateString("cs-CZ", { day: "numeric", month: "numeric" });
export const longDate = (key: string) => parseKey(key).toLocaleDateString("cs-CZ", { day: "numeric", month: "long" });
