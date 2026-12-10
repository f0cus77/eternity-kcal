// Vygeneruje iOS spouštěcí obrázky (apple-touch-startup-image) ze splashe v index.html.
// iOS je ukáže okamžitě při startu PWA, místo černé obrazovky, než naběhne webview.
// Spuštění: node scripts/startup-images.mjs  (po změně splashe v index.html spusť znovu)
import { chromium } from "playwright";
import { mkdir, readFile, writeFile } from "node:fs/promises";
import path from "node:path";

// šířka × výška v CSS px, hustota pixelů – všechny iPhony od SE 2 po 17 Pro Max
const DEVICES = [
  [375, 667, 2], [414, 896, 2], [375, 812, 3], [414, 896, 3], [390, 844, 3], [428, 926, 3],
  [393, 852, 3], [430, 932, 3], [402, 874, 3], [440, 956, 3], [420, 912, 3],
];

const html = await readFile("index.html", "utf8");
const css = html.match(/<style>([\s\S]*?)<\/style>/)[1];
const splash = html.match(/<div class="boot-splash"[\s\S]*?<\/div><\/div>/)[0];

const outDir = path.resolve("public", "splash");
await mkdir(outDir, { recursive: true });
const browser = await chromium.launch({ headless: true });
const links = [];

for (const theme of ["dark"]) { // Eternity má od 2026-12-10 jen tmavý vzhled
  for (const [w, h, dpr] of DEVICES) {
    const page = await browser.newPage({ viewport: { width: w, height: h }, deviceScaleFactor: dpr });
    await page.setContent(`<!doctype html><html class="${theme}"><head><style>html,body{margin:0;height:100%}${css}</style></head><body>${splash}</body></html>`);
    const file = `${theme}-${w * dpr}x${h * dpr}.png`;
    await page.screenshot({ path: path.join(outDir, file) });
    await page.close();
    const media = `(device-width: ${w}px) and (device-height: ${h}px) and (-webkit-device-pixel-ratio: ${dpr}) and (orientation: portrait)`;
    links.push(`    <link rel="apple-touch-startup-image" media="${media}" href="/splash/${file}" />`);
  }
}

await browser.close();
await writeFile(path.join(outDir, "links.html"), `${links.join("\n")}\n`);
console.log(`${links.length} obrázků v public/splash, odkazy v public/splash/links.html`);
