import { chromium } from "playwright";
import path from "node:path";

const baseURL = "http://127.0.0.1:8080";
const output = path.resolve("screenshots");
const browser = await chromium.launch({ headless: true, channel: "chrome" });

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

// node scripts/capture-states.mjs tyden → Dnes a Týden ve stavech ?demo=empty|one|typical|heavy,
// 375 × 812 a 1440 × 900, tmavě i světle, + chyba úložiště a otevřený panel kroků. Data jen v paměti (demo).
async function captureWeek() {
  const errors = [];
  const shot = (page, file) => page.screenshot({ path: path.join(output, `tyden-${file}.png`) });
  for (const [vp, viewport] of [["375", { width: 375, height: 812 }], ["1440", { width: 1440, height: 900 }]]) {
    for (const theme of ["dark", "light"]) {
      for (const state of ["empty", "one", "typical", "heavy"]) {
        const context = await browser.newContext({ viewport, deviceScaleFactor: 1, colorScheme: theme });
        await context.addInitScript((t) => { localStorage.setItem("eternity:theme", t); sessionStorage.setItem("eternity:intro-shown", "1"); }, theme);
        const page = await context.newPage();
        page.on("pageerror", (error) => errors.push(`${state}/${vp}/${theme}: ${error.message}`));
        page.on("console", (message) => { if (message.type() === "error") errors.push(`${state}/${vp}/${theme}: ${message.text()}`); });
        await page.goto(`${baseURL}/?demo=${state}`, { waitUntil: "networkidle" });
        await page.waitForTimeout(900);
        const tag = `${state}-${vp}-${theme}`;
        await shot(page, `dnes-${tag}`);
        await page.getByRole("button", { name: "Týden", exact: true }).click();
        const week = page.getByRole("dialog", { name: "Týden" });
        await week.waitFor();
        await page.waitForTimeout(1000);
        await shot(page, `tyden-${tag}`);
        await week.evaluate((el) => { el.scrollTo({ top: el.scrollHeight * 0.42, behavior: "instant" }); });
        await page.waitForTimeout(500);
        await shot(page, `tyden-${tag}-2`);
        await week.evaluate((el) => { el.scrollTo({ top: el.scrollHeight, behavior: "instant" }); });
        await page.waitForTimeout(400);
        await shot(page, `tyden-${tag}-3`);
        await context.close();
      }
    }
  }
  // chyba: plné úložiště (?fail=storage) – zápis váhy ukáže inline hlášku, Dnes lištu
  for (const [vp, viewport] of [["375", { width: 375, height: 812 }], ["1440", { width: 1440, height: 900 }]]) {
    const context = await browser.newContext({ viewport, deviceScaleFactor: 1, colorScheme: "dark" });
    await context.addInitScript(() => { sessionStorage.setItem("eternity:intro-shown", "1"); });
    const page = await context.newPage();
    await page.goto(`${baseURL}/?demo=empty&fail=storage`, { waitUntil: "networkidle" });
    await page.waitForTimeout(700);
    await page.getByRole("button", { name: "Zvážit se" }).click();
    await page.getByRole("dialog", { name: "Zapsat váhu" }).waitFor();
    await page.waitForTimeout(600);
    await page.getByLabel("Váha v kilogramech").fill("84.2");
    await page.getByRole("button", { name: "Uložit váhu" }).click();
    await page.waitForTimeout(400);
    await shot(page, `chyba-vaha-${vp}`);
    await page.keyboard.press("Escape");
    await page.waitForTimeout(600);
    await page.getByRole("button", { name: /Silový trénink/ }).click();
    await page.waitForTimeout(300);
    await shot(page, `chyba-dnes-${vp}`);
    // kroky: panel se sliderem (bez chyby úložiště)
    await page.goto(`${baseURL}/?demo=typical`, { waitUntil: "networkidle" });
    await page.waitForTimeout(700);
    await page.locator('[aria-controls="steps-panel"]').click();
    await page.waitForTimeout(400);
    await page.getByRole("button", { name: "8k" }).click();
    await page.waitForTimeout(500);
    await page.locator("#steps-panel").scrollIntoViewIfNeeded();
    await shot(page, `kroky-${vp}`);
    await context.close();
  }
  if (errors.length) { console.error(`Chyby v konzoli:\n${errors.join("\n")}`); process.exitCode = 1; } else console.log("Týden: screenshoty hotové, konzole bez chyb.");
}

if (process.argv[2] === "tyden") {
  await captureWeek();
} else {
  for (const [name, viewport] of [["mobile", { width: 390, height: 844 }], ["desktop", { width: 1440, height: 1000 }]]) {
    for (const state of ["empty", "loading", "error", "full", "open"]) await capture(name, viewport, state);
  }
}

await browser.close();
