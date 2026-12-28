// Vygeneruje pozadí appky do src/assets/pozadi.svg. Spuštění: node scripts/pozadi.mjs [stopy|vecnost|obzor] [soubor]
// stopy   = hvězdy na dlouhou expozici: oblouky kolem jednoho bodu, všechny stejně dlouhé (stejná doba expozice)
// vecnost = Cassiniho ovály: vrstevnice kolem dvou ohnisek, uprostřed ležatá osmička postavená na výšku
// obzor   = tma a jediná tenká hrana světla
import { writeFile } from "node:fs/promises";

const kind = process.argv[2] ?? "stopy";
const file = process.argv[3] ?? "src/assets/pozadi.svg";
const W = 640, H = 1100; // telefon 440 × 956 + přesah na pootočení
let seed = 7;
const rnd = () => ((seed = (seed * 16807) % 2147483647) / 2147483647);
const f = (n) => Math.round(n * 10) / 10;
let body = "";

if (kind === "stopy") {
  const cx = W * 0.66, cy = H * 0.3, span = 0.62;
  const at = (r, a) => `${f(cx + r * Math.cos(a))} ${f(cy + r * Math.sin(a))}`;
  for (let r = 9; r < 960; r += 5 + rnd() * 9) {
    const count = r < 60 ? 2 : 2 + Math.floor(rnd() * 3);
    for (let i = 0; i < count; i += 1) {
      const a = (i / count + rnd() * 0.5) * Math.PI * 2;
      const bright = rnd() ** 3; // pár jasných hvězd, většina slabá
      body += `<path d="M${at(r, a)}A${f(r)} ${f(r)} 0 0 1 ${at(r, a + span)}" stroke-opacity="${(0.06 + bright * 0.19).toFixed(2)}" stroke-width="${(0.7 + bright * 0.7).toFixed(1)}"/>`;
    }
  }
} else if (kind === "vecnost") {
  const cx = W / 2, cy = H * 0.47, a = 205;
  for (const k of [0.62, 0.78, 0.9, 1, 1.1, 1.24, 1.42, 1.64, 1.9, 2.2, 2.55]) {
    const b = a * k, m = [];
    for (let i = 0; i <= 180; i += 1) {
      const t = (i / 180) * Math.PI * 2, c = Math.cos(2 * t);
      const d = b ** 4 / a ** 4 - Math.sin(2 * t) ** 2;
      if (d < 0) { m.push(null); continue; }
      const r2 = c + Math.sqrt(d);
      m.push(r2 <= 0 ? null : [cx + a * Math.sqrt(r2) * Math.sin(t), cy + a * Math.sqrt(r2) * Math.cos(t), r2, c, d]);
    }
    if (k < 1) { // dvě samostatné smyčky kolem ohnisek
      for (const s of [1, -1]) {
        const out = [], inn = [], lim = 0.5 * Math.asin(k * k);
        for (let i = 0; i <= 80; i += 1) {
          const t = -lim + (2 * lim * i) / 80, c = Math.cos(2 * t), q = Math.sqrt(Math.max(0, k ** 4 - Math.sin(2 * t) ** 2));
          out.push([a * Math.sqrt(c + q), t]); inn.unshift([a * Math.sqrt(Math.max(0, c - q)), t]);
        }
        body += `<path d="M${[...out, ...inn].map(([r, t]) => `${f(cx + r * Math.sin(t))} ${f(cy + s * r * Math.cos(t))}`).join("L")}Z" stroke-opacity=".09"/>`;
      }
    } else body += `<path d="M${m.filter(Boolean).map((p) => `${f(p[0])} ${f(p[1])}`).join("L")}Z" stroke-opacity="${k === 1 ? 0.26 : (0.13 / k).toFixed(2)}" stroke-width="${k === 1 ? 1.2 : 0.8}"/>`;
  }
} else {
  body = `<defs><radialGradient id="g" cx=".5" cy=".5" r=".5"><stop offset=".93" stop-color="#fff" stop-opacity="0"/><stop offset=".985" stop-color="#fff" stop-opacity=".07"/><stop offset=".992" stop-color="#fff" stop-opacity=".34"/><stop offset=".994" stop-color="#fff" stop-opacity="0"/></radialGradient><linearGradient id="l"><stop offset=".1" stop-color="#fff" stop-opacity="0"/><stop offset=".6" stop-color="#fff"/><stop offset=".95" stop-color="#fff" stop-opacity="0"/></linearGradient><mask id="m"><rect width="${W}" height="${H}" fill="url(#l)"/></mask></defs><g mask="url(#m)" stroke="none"><circle cx="${W * 0.45}" cy="${H * 0.42 + 900}" r="900" fill="url(#g)"/></g>`;
}
await writeFile(file, `<svg xmlns="http://www.w3.org/2000/svg" width="${W}" height="${H}" viewBox="0 0 ${W} ${H}" fill="none" stroke="#fff" stroke-linecap="round" stroke-width=".8">${body}</svg>\n`);
