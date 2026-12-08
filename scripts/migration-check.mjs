// Migrace úložiště v2 → v3 (kroky boolean → číslo) na skutečném prohlížeči a skutečném localStorage.
// Spuštění (běží dev server na 8080): node scripts/migration-check.mjs
import { chromium } from "playwright";
import assert from "node:assert/strict";

const dateKey = (d) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
const today = dateKey(new Date());
const yesterday = dateKey(new Date(Date.now() - 86400000));
const older = dateKey(new Date(Date.now() - 3 * 86400000));
const m = (kcal, protein) => ({ kcal, protein, carbs: 10, fat: 5, fibre: 0, sugar: 0 });
const meals = [
  { id: "old-1", timestamp: Date.now() - 3600000, date: today, items: [{ id: "i1", name: "Tvaroh", grams: 250, ...m(300, 30) }], total: m(300, 30), comment: "" },
  { id: "old-2", timestamp: Date.now() - 90000000, date: yesterday, items: [{ id: "i2", name: "Guláš", grams: 400, ...m(700, 40) }], total: m(700, 40), comment: "", imageUrl: "data:image/png;base64,AAAA" },
];
const customFoods = [{ id: "mine-1", name: "Moje granola", macrosPerServing: m(420, 12), unit: "grams", servingGrams: 100 }];
const goals = { kcal: 2400, protein: 150, carbs: 265, fat: 70, fibre: 30, sugar: 50 };
const oldStore = { state: { meals, customFoods, goals, aiSuggestionsEnabled: false, activity: { [today]: { strength: true, steps: true }, [yesterday]: { steps: false }, [older]: { strength: true } } }, version: 2 };
const weights = [{ date: yesterday, weight_kg: 84.1 }];
const profile = { weight_kg: 86, target_weight_kg: 80, target_date: "2027-05-01", goal: "lose_weight", created_at: "2026-10-01T00:00:00.000Z", tdee: 2600, daily_calorie_goal: 2400 };

const browser = await chromium.launch({ headless: true, channel: "chrome" });
const context = await browser.newContext({ viewport: { width: 375, height: 812 } });
const errors = [];
await context.addInitScript(({ store, weights, profile }) => {
  if (sessionStorage.getItem("seeded")) return; // jen při prvním načtení – reload pak čte migrovaná data
  sessionStorage.setItem("seeded", "1");
  sessionStorage.setItem("eternity:intro-shown", "1");
  localStorage.clear();
  localStorage.setItem("kalorie-personal-v1", JSON.stringify(store));
  localStorage.setItem("eternity:weights:v1", JSON.stringify(weights));
  localStorage.setItem("kalorie:profile:v2", JSON.stringify(profile));
}, { store: oldStore, weights, profile });
const page = await context.newPage();
page.on("pageerror", (e) => errors.push(e.message));
page.on("console", (msg) => { if (msg.type() === "error") errors.push(msg.text()); });

await page.goto("http://127.0.0.1:8080/", { waitUntil: "networkidle" });
await page.waitForTimeout(800);
const read = () => page.evaluate(() => ({ store: JSON.parse(localStorage.getItem("kalorie-personal-v1")), weights: localStorage.getItem("eternity:weights:v1"), profile: localStorage.getItem("kalorie:profile:v2") }));
const after = await read();

assert.equal(after.store.version, 3, "verze úložiště");
assert.deepEqual(after.store.state.activity, { [today]: { strength: true, steps: 10000 }, [yesterday]: { strength: false, steps: 0 }, [older]: { strength: true, steps: 0 } });
assert.deepEqual(after.store.state.meals, meals, "jídla beze změny (včetně fotky)");
assert.deepEqual(after.store.state.goals, goals, "cíle beze změny");
assert.equal(after.store.state.aiSuggestionsEnabled, false);
assert.ok(after.store.state.customFoods.some((f) => f.id === "mine-1"), "vlastní jídlo zůstalo");
assert.equal(after.weights, JSON.stringify(weights), "váhy beze změny");
assert.equal(after.profile, JSON.stringify(profile), "profil beze změny");
await page.getByText("10 000 kroků").waitFor();

// druhé načtení: v3 se už nemigruje znovu a nic se neztratí
await page.reload({ waitUntil: "networkidle" });
await page.waitForTimeout(600);
const again = await read();
assert.deepEqual(again.store.state.activity, after.store.state.activity);
assert.deepEqual(again.store.state.meals, meals);

// kroky se dají změnit a uloží se jako číslo
await page.locator('[aria-controls="steps-panel"]').click();
await page.getByRole("button", { name: "8k" }).click();
await page.waitForTimeout(300);
const changed = await read();
assert.equal(changed.store.state.activity[today].steps, 8000);

assert.deepEqual(errors, [], "konzole bez chyb");
console.log("Migrace OK: steps true → 10 000, false/chybí → 0; jídla (2, včetně fotky), cíle, vlastní jídla, váhy a profil beze změny; po reloadu stabilní; 8k se uloží jako 8000.");
await browser.close();
