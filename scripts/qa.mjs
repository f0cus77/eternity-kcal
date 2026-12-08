import { chromium } from "playwright";

const browser = await chromium.launch({ headless: true });
const context = await browser.newContext({ viewport: { width: 390, height: 844 }, colorScheme: "dark" });
const page = await context.newPage();
const errors = [];
page.on("pageerror", (error) => errors.push(error.message));
page.on("console", (message) => { if (message.type() === "error") errors.push(message.text()); });

await page.goto("http://127.0.0.1:8080", { waitUntil: "networkidle" });

const training = page.getByRole("switch");
await training.click();
if (await training.getAttribute("aria-checked") !== "true") throw new Error("Training switch did not activate");

await page.getByRole("button", { name: "Historie" }).click();
await page.getByRole("dialog", { name: "Historie" }).waitFor();
await page.getByRole("button", { name: "Zpět" }).click();

await page.getByRole("button", { name: "Moje jídla" }).click();
await page.getByRole("dialog", { name: "Moje jídla" }).waitFor();
await page.getByRole("button", { name: "Zpět" }).click();

await page.getByRole("button", { name: "Zapsat jídlo" }).click();
const composer = page.getByRole("dialog", { name: "Zapsat jídlo" });
await composer.waitFor();
await page.getByRole("tab", { name: "Uložená" }).click();
await composer.getByText("Protein, 1 odměrka", { exact: true }).waitFor();
await composer.locator("article").filter({ hasText: "Protein, 1 odměrka" }).getByRole("button", { name: "Přidat" }).click();
await composer.waitFor({ state: "hidden" });
await page.locator(".protein-value strong").filter({ hasText: "24,4" }).waitFor();
if (await page.getByText("Klepni a zapiš jídlo.").count()) throw new Error("First-log mascot hint remained visible");

if (errors.length) throw new Error(`Browser errors:\n${errors.join("\n")}`);
console.log("QA passed: training switch, full-screen sheets, mascot composer, saved food logging, protein update, and first-run hint dismissal.");
await browser.close();
