// Oblíbená jídla pro hero: kolik kusů se ještě vejde do dnešního kcal limitu.
// kcal jsou odhady na 1 kus. Nové jídlo = nový řádek v TREATS.
// forms = tvar pro 1 / 2–4 / 5+ kusů (4. pád: "můžeš si dát 2 košíčky").

export interface Treat {
  id: string;
  /** kcal na 1 kus */
  kcal: number;
  forms: [one: string, few: string, many: string];
}

export const TREATS: Treat[] = [
  // Reese's Peanut Butter Cups: balení 2 ks = 42 g ≈ 220 kcal → 1 košíček ≈ 110 kcal
  { id: "reeses", kcal: 110, forms: ["košíček Reese's", "košíčky Reese's", "košíčků Reese's"] },
  // Pizzaman Liberec: 1/8 pizzy 40 cm (tenké křupavé těsto, celá ≈ 1 850 kcal) ≈ 230 kcal
  { id: "pizzaman", kcal: 230, forms: ["kousek Pizzamana", "kousky Pizzamana", "kousků Pizzamana"] },
  // McDonald's McSundae karamel ≈ 290 kcal + extra karamel ≈ 70 kcal
  { id: "mcsundae", kcal: 360, forms: ["McSundae", "McSundae", "McSundae"] },
];

/** Doporučení smí zbývající limit přetáhnout nejvýš o tolik kcal. */
export const TREAT_TOLERANCE = 150;

export interface TreatPick {
  treat: Treat;
  count: number;
  /** "2 košíčky Reese's" bez čísla → "košíčky Reese's" */
  label: string;
}

export function treatCount(remainingKcal: number, treat: Treat, tolerance = TREAT_TOLERANCE): number {
  if (!Number.isFinite(remainingKcal)) return 0;
  return Math.max(0, Math.floor((remainingKcal + tolerance) / treat.kcal));
}

export function treatLabel(count: number, treat: Treat): string {
  const [one, few, many] = treat.forms;
  if (count === 1) return one;
  if (count >= 2 && count <= 4) return few;
  return many;
}

/**
 * Vybere jedno jídlo, které se vejde aspoň jednou. `seed` drží výběr stabilní
 * mezi rendery; jiný seed = jiné jídlo. Když se nevejde nic, vrací null.
 */
export function pickTreat(remainingKcal: number, seed: number, treats: Treat[] = TREATS): TreatPick | null {
  const fits = treats
    .map((treat) => ({ treat, count: treatCount(remainingKcal, treat) }))
    .filter((entry) => entry.count >= 1);
  if (fits.length === 0) return null;
  const index = ((Math.floor(seed) % fits.length) + fits.length) % fits.length;
  const { treat, count } = fits[index];
  return { treat, count, label: treatLabel(count, treat) };
}
