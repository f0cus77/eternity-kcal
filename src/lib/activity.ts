// Kolik kcal přičíst k dennímu cíli za trénink a kroky. Čistý výdej navíc nad klidovým metabolismem,
// který už v cíli je (jinak by se počítal dvakrát). 1 MET = 1 kcal/kg/h (Compendium of Physical Activities 2024).

export type ActivityKind = "strength" | "steps";
/** Den: silový trénink ano/ne a skutečný počet kroků (od verze 3 úložiště; dřív boolean = 10 000). */
export interface DayActivity {
  strength?: boolean;
  steps?: number;
}

/** Když uživatel ještě nezapsal váhu. */
export const FALLBACK_WEIGHT = 75;

// Silový trénink: 60 min, 5,0 MET (Compendium 02052 – dřepy, mrtvé tahy). Navíc nad klidem (5 − 1) MET × kg × 1 h,
// k tomu +15 % za zvýšený výdej po tréninku (EPOC, regenerace) – odhad z literatury.
const STRENGTH_NET_MET_HOURS = 4;
const EPOC_SHARE = 0.15;

// Chůze ~5 km/h: 3,8 MET (Compendium 17190) → čistě (3,8 − 1) / 5 ≈ 0,56 kcal/kg/km.
export const WALK_NET_KCAL_PER_KG_KM = 0.56;
// Délka kroku 0,75 m – odhad pro dospělého při běžné chůzi (bez měření konkrétního člověka).
export const STEP_LENGTH_M = 0.75;
// Pod 1 000 kroků nic nepřičítáme: běžný pohyb po bytě a do práce už je v základním cíli
// (cíl počítá s mírnou denní aktivitou). Hranice 1 000 je odhad.
export const STEPS_FLOOR = 1000;
/** Dřívější přepínač „10 000 kroků“ – na tolik se migruje `steps: true`. */
export const LEGACY_STEPS = 10000;

const round10 = (value: number) => Math.round(value / 10) * 10;
const kgOf = (weightKg: number | null) => (weightKg && weightKg > 25 ? weightKg : FALLBACK_WEIGHT);

export const strengthKcal = (weightKg: number | null) => round10(STRENGTH_NET_MET_HOURS * kgOf(weightKg) * (1 + EPOC_SHARE));

/** kcal za kroky: 0,56 × kg × km, km = kroky × 0,75 m. Pod 1 000 kroků 0. */
export function stepsKcal(steps: number | undefined, weightKg: number | null): number {
  if (!steps || steps < STEPS_FLOOR) return 0;
  return round10(WALK_NET_KCAL_PER_KG_KM * kgOf(weightKg) * ((steps * STEP_LENGTH_M) / 1000));
}

export const activityBonus = (day: DayActivity | undefined, weightKg: number | null) =>
  (day?.strength ? strengthKcal(weightKg) : 0) + stepsKcal(day?.steps, weightKg);

/** Převod starého formátu (steps: boolean) na čísla. Idempotentní – čísla nechá být. */
export function normalizeActivity(raw: unknown): Record<string, DayActivity> {
  if (!raw || typeof raw !== "object") return {};
  const out: Record<string, DayActivity> = {};
  for (const [date, value] of Object.entries(raw as Record<string, unknown>)) {
    if (!value || typeof value !== "object") continue;
    const day = value as { strength?: unknown; steps?: unknown };
    const steps = typeof day.steps === "number" && Number.isFinite(day.steps)
      ? Math.max(0, Math.round(day.steps))
      : day.steps === true ? LEGACY_STEPS : 0;
    out[date] = { strength: Boolean(day.strength), steps };
  }
  return out;
}
