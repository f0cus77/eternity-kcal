// Kolik kcal přičíst k dennímu cíli za trénink a kroky. Čistý výdej navíc nad klidovým metabolismem,
// který už v cíli je (jinak by se počítal dvakrát). 1 MET = 1 kcal/kg/h (Compendium of Physical Activities 2024).

export type ActivityKind = "strength" | "steps";
export type DayActivity = Partial<Record<ActivityKind, boolean>>;

/** Když uživatel ještě nezapsal váhu. */
export const FALLBACK_WEIGHT = 75;

// Silový trénink: 60 min, 5,0 MET (Compendium 02052 – dřepy, mrtvé tahy). Navíc nad klidem (5 − 1) MET × kg × 1 h,
// k tomu +15 % za zvýšený výdej po tréninku (EPOC, regenerace) – odhad z literatury.
const STRENGTH_NET_MET_HOURS = 4;
const EPOC_SHARE = 0.15;

// 10 000 kroků ≈ 7,5 km (krok 0,75 m) chůzí ~5 km/h: 3,8 MET (Compendium 17190) → čistě (3,8 − 1) / 5 ≈ 0,56 kcal/kg/km.
const STEPS_KM = 7.5;
const WALK_NET_KCAL_PER_KG_KM = 0.56;

const round10 = (value: number) => Math.round(value / 10) * 10;

export function activityKcal(kind: ActivityKind, weightKg: number | null): number {
  const kg = weightKg && weightKg > 25 ? weightKg : FALLBACK_WEIGHT;
  return kind === "strength"
    ? round10(STRENGTH_NET_MET_HOURS * kg * (1 + EPOC_SHARE))
    : round10(WALK_NET_KCAL_PER_KG_KM * kg * STEPS_KM);
}

export const activityBonus = (day: DayActivity | undefined, weightKg: number | null) =>
  (day?.strength ? activityKcal("strength", weightKg) : 0) + (day?.steps ? activityKcal("steps", weightKg) : 0);
