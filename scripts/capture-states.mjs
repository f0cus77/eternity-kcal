import { chromium } from "playwright";
import path from "node:path";

const baseURL = "http://127.0.0.1:8080";
const output = path.resolve("screenshots");
const browser = await chromium.launch({ headless: true });

const dateKey = (date) => `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, "0")}-${String(date.getDate()).padStart(2, "0")}`;
const today = dateKey(new Date());
const macros = (kcal, protein, carbs, fat, fibre = 0, sugar = 0) => ({ kcal, protein, carbs, fat, fibre, sugar });
const fullMeals = [
  { id: "screen-breakfast", timestamp: Date.now() - 24000000, date: today, items: [{ id: "food-1", name: "Vejce a žitný chléb", grams: 260, ...macros(420, 30, 37, 18, 7, 4) }], total: macros(420, 30, 37, 18, 7, 4), comment: "" },
  { id: "screen-lunch", timestamp: Date.now() - 15000000, date: today, items: [{ id: "food-2", name: "Kuřecí prsa, syrová", grams: 430, ...macros(638, 55, 72, 12, 5, 2) }], total: macros(638, 55, 72, 12, 5, 2), comment: "" },
  { id: "screen-snack", timestamp: Date.now() - 5000000, date: today, items: [{ id: "food-3", name: "Protein a banán", grams: 153, ...macros(308, 26, 36, 5, 4, 17) }], total: macros(308, 26, 36, 5, 4, 17), comment: "" },
];

const store = (meals = []) => JSON.stringify({
  state: {
    meals,
    customFoods: [
      { id: "preset-chicken-breast-raw-cz", name: "Kuřecí prsa, syrová", macrosPerServing: macros(102, 22.8, 0, 1.2), unit: "grams", servingGrams: 100, locked: true },
      { id: "preset-protein-33g", name: "Protein, 1 odměrka", macrosPerServing: macros(125, 24.4, 1.8, 2, 1, 1.4), unit: "serving", servingGrams: 33, maxServings: 3, locked: true },
    ],
    goals: macros(2250, 140, 265, 70, 30, 50),
    aiSuggestionsEnabled: true,
  },
  version: 2,
});

async function pageFor(viewport, meals = []) {
  const context = await browser.newContext({ viewport, deviceScaleFactor: 1, colorScheme: "dark" });
  await context.addInitScript(({ value, hasMeals }) => {
    localStorage.clear();
    localStorage.setItem("kalorie-personal-v1", value);
    if (hasMeals) localStorage.setItem("eternity:mascot-hint-dismissed", "true");
  }, { value: store(meals), hasMeals: meals.length > 0 });
  const page = await context.newPage();
  page.on("pageerror", (error) => console.error(error.message));
  page.on("console", (message) => { if (message.type() === "error" && !message.text().includes("503")) console.error(message.text()); });
  return { context, page };
}

async function openComposer(page) {
  await page.getByRole("button", { name: "Zapsat jídlo" }).click();
  await page.getByRole("dialog", { name: "Zapsat jídlo" }).waitFor();
  await page.waitForTimeout(720);
}

async function capture(name, viewport, state) {
  const { context, page } = await pageFor(viewport, state === "full" ? fullMeals : []);
  if (state === "loading") {
    await page.route("**/api/analyze", async (route) => {
      await new Promise((resolve) => setTimeout(resolve, 10000));
      await route.fulfill({ status: 200, contentType: "application/json", body: JSON.stringify({ items: [], comment: "" }) });
    });
  }
  if (state === "error") {
    await page.route("**/api/analyze", (route) => route.fulfill({ status: 503, contentType: "application/json", body: JSON.stringify({ error: "Jídlo se neuložilo, jsi offline. Uložím ho, až se připojíš." }) }));
  }

  await page.goto(baseURL, { waitUntil: "networkidle" });
  await page.waitForTimeout(320);
  if (["open", "loading", "error"].includes(state)) await openComposer(page);
  if (state === "loading" || state === "error") {
    await page.getByPlaceholder(/Co jsi snědl/i).fill("250 g kuřecích prsou a 200 g rýže");
    await page.getByRole("button", { name: "Pokračovat" }).click();
    await page.getByTestId(state === "loading" ? "analysis-loading" : "analysis-error").waitFor();
  }
  await page.screenshot({ path: path.join(output, `round2-${name}-${state}.png`), fullPage: false });
  await context.close();
}

for (const [name, viewport] of [["mobile", { width: 390, height: 844 }], ["desktop", { width: 1440, height: 1000 }]]) {
  for (const state of ["empty", "loading", "error", "full", "open"]) await capture(name, viewport, state);
}

await browser.close();
