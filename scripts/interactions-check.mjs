// Interakce, které závisí na dni a času: pondělní řádek review, neděle večer „Tento týden zatím“,
// ranní čip váhy → věta s trendem, scrubber grafu, chytrý cíl Použít + Vrátit. Data jen demo (paměť).
// Spuštění (dev server na 8080): node scripts/interactions-check.mjs
import { chromium } from "playwright";
import assert from "node:assert/strict";
import path from "node:path";

const out = path.resolve("screenshots");
const browser = await chromium.launch({ headless: true, channel: "chrome" });
const errors = [];

async function open(url, time, viewport = { width: 375, height: 812 }) {
  const context = await browser.newContext({ viewport, colorScheme: "dark" });
  await context.addInitScript(() => sessionStorage.setItem("eternity:intro-shown", "1"));
  const page = await context.newPage();
  if (time) await page.clock.setFixedTime(new Date(time));
  page.on("pageerror", (e) => errors.push(e.message));
  page.on("console", (m) => { if (m.type() === "error") errors.push(m.text()); });
  await page.goto(url, { waitUntil: "networkidle" });
  await page.waitForTimeout(700);
  return { context, page };
}

// 1) pondělí: řádek „Review minulého týdne je hotové“ → Týden na review → po návratu zmizí
{
  const { context, page } = await open("http://127.0.0.1:8080/?demo=typical", "2026-12-07T08:30:00");
  const line = page.getByRole("button", { name: /Review minulého týdne je hotové/ });
  await line.waitFor();
  await page.screenshot({ path: path.join(out, "tyden-pondeli-dnes-375.png") });
  await line.click();
  const week = page.getByRole("dialog", { name: "Týden" });
  await week.waitFor();
  await page.waitForTimeout(900);
  await page.screenshot({ path: path.join(out, "tyden-pondeli-review-375.png") });
  const reviewTop = await page.locator(".review .eyebrow").last().evaluate((el) => el.getBoundingClientRect().top);
  assert.ok(reviewTop < 300, `review není nahoře (${reviewTop})`);
  await page.getByRole("button", { name: "Zpět" }).click();
  await page.waitForTimeout(500);
  assert.equal(await line.count(), 0, "řádek review po otevření nezmizel");
  await context.close();
}

// 2) neděle 19:00: „Tento týden zatím“ nad minulým týdnem
{
  const { context, page } = await open("http://127.0.0.1:8080/?demo=typical", "2026-12-13T19:00:00");
  await page.getByRole("button", { name: "Týden", exact: true }).click();
  await page.getByRole("dialog", { name: "Týden" }).waitFor();
  await page.getByText("Tento týden zatím").scrollIntoViewIfNeeded();
  await page.waitForTimeout(400);
  await page.screenshot({ path: path.join(out, "tyden-nedele-vecer-375.png") });
  await context.close();
}

// 3) ranní čip → zápis váhy → věta s trendem na 3 s → zmizí
{
  const { context, page } = await open("http://127.0.0.1:8080/?demo=typical");
  await page.getByRole("button", { name: "Zvážit se" }).click();
  await page.getByRole("dialog", { name: "Zapsat váhu" }).waitFor();
  await page.waitForTimeout(500);
  await page.getByLabel("Váha v kilogramech").fill("83.9");
  await page.getByRole("button", { name: "Uložit váhu" }).click();
  const flash = page.getByText(/^Trend \d+,\d kg/);
  await flash.waitFor();
  await page.waitForTimeout(400);
  await page.screenshot({ path: path.join(out, "tyden-vazeni-trend-375.png") });
  console.log(`  po vážení: ${await flash.textContent()}`);
  await flash.waitFor({ state: "detached", timeout: 4500 });
  assert.equal(await page.getByRole("button", { name: "Zvážit se" }).count(), 0, "čip se vrátil po zvážení");
  await context.close();
}

// 4) scrubber grafu + chytrý cíl Použít / Vrátit (1440)
{
  const { context, page } = await open("http://127.0.0.1:8080/?demo=typical", null, { width: 1440, height: 900 });
  await page.getByRole("button", { name: "Týden", exact: true }).click();
  await page.getByRole("dialog", { name: "Týden" }).waitFor();
  await page.waitForTimeout(800);
  const plot = page.locator(".trend-chart__plot");
  await plot.scrollIntoViewIfNeeded();
  const box = await plot.boundingBox();
  await page.mouse.move(box.x + box.width * 0.55, box.y + box.height / 2);
  await page.waitForTimeout(200);
  const readout = await page.locator(".tc-readout").textContent();
  assert.match(readout, /trend \d+,\d/);
  await page.screenshot({ path: path.join(out, "tyden-scrubber-1440.png") });
  const apply = page.getByRole("button", { name: /^Použít/ });
  if (await apply.count()) {
    const label = await apply.textContent();
    await apply.click();
    await page.getByText(/^Denní cíl .* kcal\.$/).waitFor();
    await page.waitForTimeout(700);
    await page.screenshot({ path: path.join(out, "tyden-chytry-cil-toast-1440.png") });
    await page.getByRole("button", { name: "Vrátit" }).click();
    await page.waitForTimeout(300);
    console.log(`  chytrý cíl: „${label}“ → toast → Vrátit OK`);
  } else console.log("  chytrý cíl: doporučení se od cíle neliší o ≥ 75 kcal (tlačítko není)");
  await context.close();
}

await browser.close();
assert.deepEqual(errors, [], `konzole: ${errors.join(" | ")}`);
console.log("Interakce OK: pondělní review, neděle večer, čip váhy, scrubber, chytrý cíl. Konzole bez chyb.");
