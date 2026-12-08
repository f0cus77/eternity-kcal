// Kontrola výpočtů (trend, týdenní rozpočet, chytrý cíl, review, kroky) na ručně spočítaných číslech.
// Spuštění: node --test scripts/calc.test.mjs
// Logiku v .ts přeloží esbuild (je ve Vite), testuje se tedy přesně kód, který běží v appce.
import { build } from "esbuild";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { pathToFileURL } from "node:url";
import test, { after } from "node:test";
import assert from "node:assert/strict";

const root = path.resolve(import.meta.dirname, "..");
const dir = mkdtempSync(path.join(tmpdir(), "eternity-calc-"));
const outfile = path.join(dir, "calc.mjs");
await build({
  stdin: {
    contents: `export * from "@/lib/trend"; export * from "@/lib/week"; export * from "@/lib/smart-goal"; export * from "@/lib/review"; export * from "@/lib/activity"; export * from "@/lib/dates";`,
    resolveDir: root,
    loader: "ts",
  },
  bundle: true,
  format: "esm",
  platform: "node",
  outfile,
  alias: { "@": path.join(root, "src") },
  logLevel: "error",
});
const calc = await import(pathToFileURL(outfile).href);
after(() => rmSync(dir, { recursive: true, force: true }));

const close = (actual, expected, eps = 1e-6, label = "") => assert.ok(Math.abs(actual - expected) < eps, `${label} ${actual} ≠ ${expected}`);
const totalsOf = (obj) => new Map(Object.entries(obj).map(([key, kcal]) => [key, typeof kcal === "number" ? { kcal, protein: 0, meals: 1 } : kcal]));

test("trend: EWMA α = 0,1, mezera se dopočítá po dnech", () => {
  const s = calc.trendSeries([{ date: "2026-12-01", weight_kg: 80 }, { date: "2026-12-03", weight_kg: 82 }]);
  assert.equal(s.length, 3);
  close(s[0].trend, 80);
  close(s[1].trend, 80.1); // den 2: dopočtená váha 81 → 80 + 0,1 × 1
  assert.equal(s[1].weight, undefined);
  close(s[2].trend, 80.29); // den 3: 80,1 + 0,1 × (82 − 80,1)
  assert.equal(s[2].weight, 82);
  console.log("  trend 80 → 82 kg za 2 dny: 80,00 / 80,10 / 80,29");
});

test("trend: konstantní váha = konstantní trend; trendAt bere poslední známou hodnotu", () => {
  const s = calc.trendSeries([{ date: "2026-11-01", weight_kg: 84 }, { date: "2026-11-10", weight_kg: 84 }]);
  assert.ok(s.every((p) => Math.abs(p.trend - 84) < 1e-9));
  assert.equal(calc.trendAt(s, "2026-10-31"), null);
  close(calc.trendAt(s, "2026-12-31"), 84);
});

test("tempo: lineární regrese trendu za 14 dní v kg/týden", () => {
  const series = Array.from({ length: 20 }, (_, i) => ({ date: calc.addDays("2026-11-01", i), trend: 90 - 0.1 * i }));
  close(calc.trendPace(series), -0.7, 1e-9, "tempo");
  assert.equal(calc.trendPace(series.slice(0, 5)), null); // méně než týden dat
});

test("odhad cíle: 84 → 80 kg tempem −0,5 kg/týden = 8 týdnů", () => {
  const e = calc.estimateTarget(84, -0.5, 80, "2026-12-08");
  assert.equal(e.kind, "date");
  assert.equal(e.date, "2027-02-02"); // +56 dní
  assert.equal(calc.estimateTarget(84, 0.1, 80, "2026-12-08").kind, "off"); // špatný směr
  assert.equal(calc.estimateTarget(84, -0.03, 80, "2026-12-08").kind, "off"); // pod 0,05 kg/týden
  assert.equal(calc.estimateTarget(80.1, -0.5, 80, "2026-12-08").kind, "reached");
});

test("TDEE: brief – 21 dní po 2 000 kcal, trend 85,0 → 84,4 ≈ 2 220 kcal", () => {
  close(calc.tdeeFrom(2000, 84.4 - 85.0, 21), 2220, 1e-6, "tdeeFrom");
  const today = "2026-12-08";
  const first = calc.addDays(today, -21);
  const totals = new Map();
  for (let i = 0; i < 21; i += 1) totals.set(calc.addDays(first, i), { kcal: 2000, protein: 0, meals: 1 });
  // trend přesně 85,0 na konci dne před oknem → lineárně 84,4 na konci posledního dne okna
  const series = Array.from({ length: 22 }, (_, i) => ({ date: calc.addDays(first, i - 1), trend: 85 - (0.6 * i) / 21 }));
  const weights = [0, 7, 14, 20].map((i) => ({ date: calc.addDays(first, i), weight_kg: 85 }));
  const r = calc.estimateTdee(totals, weights, series, today);
  assert.equal(r.status, "ready");
  assert.equal(r.days, 21);
  close(r.tdee, 2220, 1e-6, "estimateTdee");
  console.log(`  TDEE = 2000 − (−0,6 × 7700) / 21 = ${r.tdee.toFixed(1)} kcal`);
});

test("TDEE: málo dat → učí se (chybí dny a vážení)", () => {
  const today = "2026-12-08";
  const totals = totalsOf({ "2026-12-01": 2000, "2026-12-02": 2100 });
  const weights = [{ date: "2026-12-01", weight_kg: 85 }];
  const r = calc.estimateTdee(totals, weights, calc.trendSeries(weights), today);
  assert.equal(r.status, "learning");
  assert.equal(r.needDays, 12);
  assert.equal(r.needWeighIns, 3);
});

test("doporučený cíl: TDEE − deficit, tempo z profilu ořezané na 1 % váhy", () => {
  assert.equal(calc.recommendGoal(2220, -0.5), 1670); // 2220 − 0,5 × 7700 / 7 = 1670
  assert.equal(calc.recommendGoal(1500, -1), 1200); // spodní mez
  const p = calc.targetPace({ target_weight_kg: 80, target_date: "2027-02-16" }, 85, "2026-12-08"); // 10 týdnů
  close(p.kgPerWeek, -0.5, 1e-9, "tempo z profilu");
  assert.equal(p.capped, false);
  const fast = calc.targetPace({ target_weight_kg: 70, target_date: "2027-01-12" }, 85, "2026-12-08"); // 5 týdnů → −3 kg/týden
  close(fast.kgPerWeek, -0.85, 1e-9, "ořez 1 %");
  assert.equal(fast.capped, true);
  assert.equal(calc.targetPace(null, 85, "2026-12-08").kgPerWeek, -0.5);
});

test("týden: nezapsaný minulý den se nepočítá do rozpočtu ani snědeno", () => {
  // středa 9. 12.; Po 2 200, Út nic, St zatím 800; základ 2 000, bez aktivity
  const w = calc.weekBudget({ today: "2026-12-09", totals: totalsOf({ "2026-12-07": 2200, "2026-12-09": 800 }), activity: {}, baseKcal: 2000, weightKg: 80 });
  assert.equal(w.budget, 12000); // Po + St..Ne = 6 × 2 000
  assert.equal(w.eaten, 3000);
  assert.equal(w.remaining, 9000);
  assert.equal(w.daysLeft, 5);
  assert.equal(w.recommended, 1960); // (9 000 + 800) / 5
  assert.deepEqual(w.days.map((d) => d.status), ["past", "unlogged", "today", "future", "future", "future", "future"]);
  console.log("  St: rozpočet 12 000, snědeno 3 000, zbývá 9 000, doporučeno 1 960/den");
});

test("týden: přejedený týden → podlaha 80 % základu", () => {
  const totals = totalsOf(Object.fromEntries(["07", "08", "09", "10", "11"].map((d) => [`2026-12-${d}`, 3000])));
  const w = calc.weekBudget({ today: "2026-12-12", totals, activity: {}, baseKcal: 2000, weightKg: 80 });
  assert.equal(w.remaining, -1000);
  assert.equal(w.floored, true);
  assert.equal(w.recommended, 1600);
});

test("týden: aktivita zvedá cíl dne", () => {
  const w = calc.weekBudget({ today: "2026-12-07", totals: new Map(), activity: { "2026-12-07": { strength: true, steps: 10000 } }, baseKcal: 2000, weightKg: 75 });
  assert.equal(w.days[0].goal, 2000 + 350 + 320); // trénink 4 × 75 × 1,15 = 345 → 350; kroky 315 → 320
});

test("kroky: kcal = 0,56 × kg × kroky × 0,75 / 1000, pod 1 000 nic", () => {
  assert.equal(calc.stepsKcal(999, 80), 0);
  assert.equal(calc.stepsKcal(10000, 75), 320);
  assert.equal(calc.stepsKcal(8500, 82), 290); // 0,56 × 82 × 6,375 = 292,7
  assert.equal(calc.stepsKcal(0, 82), 0);
});

test("migrace kroků: true → 10 000, false/chybí → 0, čísla beze změny", () => {
  const out = calc.normalizeActivity({ a: { strength: true, steps: true }, b: { steps: false }, c: { strength: true }, d: { steps: 7500 } });
  assert.deepEqual(out, { a: { strength: true, steps: 10000 }, b: { strength: false, steps: 0 }, c: { strength: true, steps: 0 }, d: { strength: false, steps: 7500 } });
  assert.deepEqual(calc.normalizeActivity(out), out); // idempotentní
});

test("review: věty podle výsledku", () => {
  const base = { monday: "2026-11-30", activity: {}, baseKcal: 2000, proteinGoal: 140, weightKg: 80 };
  const days = (kcal, protein = 150, n = 7) => totalsOf(Object.fromEntries(calc.weekDays("2026-11-30").slice(0, n).map((d, i) => [d, { kcal: Array.isArray(kcal) ? kcal[i] : kcal, protein, meals: 3 }])));
  const down = Array.from({ length: 10 }, (_, i) => ({ date: calc.addDays("2026-11-27", i), trend: 85 - 0.05 * i, weight: 85 }));
  assert.equal(calc.weekReview({ ...base, totals: days(1950), series: [] }).verdict, "Týden v suchu. 7/7 dní bílkoviny. Klasika.");
  assert.match(calc.weekReview({ ...base, totals: days(1950, 100), series: [] }).verdict, /bílkoviny jen 0\/7/);
  assert.equal(calc.weekReview({ ...base, totals: days([2000, 2000, 2000, 2000, 2000, 3200, 3000]), series: down }).verdict, "Víkend ujel, trend stejně dolů. Pokračuj.");
  assert.match(calc.weekReview({ ...base, totals: days(2400), series: [] }).verdict, /Zprasený o ~400 kcal/);
  assert.match(calc.weekReview({ ...base, totals: days(2000, 150, 3), series: [] }).verdict, /Zapsané jen 3 dny/);
  const r = calc.weekReview({ ...base, totals: days(1950), series: down });
  close(r.trendDelta, -0.35, 1e-9, "trend za týden"); // 29. 11. (84,9) → 6. 12. (84,55)
});
