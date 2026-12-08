/**
 * Šplouchnutí maskota o okraj obrazovky: korunka kapek odstříkne od stěny dovnitř, stěna je
 * přitáhne zpátky (jako hladina ve skleničce) a kapky se vsáknou do blány, která se po stěně
 * roztekla. Kreslí se do jednoho canvasu; smyčka běží jen dokud něco letí.
 */

const PALETTE = ["#335fcf", "#9342c1", "#da3dc0", "#f950a1", "#ff746e", "#ff9344"]; // GTA VI západ slunce
const MAX_DROPS = 64;
const PULL = 2600; // px/s² zpátky ke stěně
const LIFE = 0.75;

interface Drop { x: number; y: number; vx: number; vy: number; r: number; color: string; age: number; sink: number }
interface Film { x: number; y: number; tx: number; ty: number; nx: number; ny: number; size: number; color: string; age: number }
interface Wall { nx: number; ny: number; d: number }

let canvas: HTMLCanvasElement | null = null;
let ctx: CanvasRenderingContext2D | null = null;
let dpr = 1;
let frame = 0;
let last = 0;
const drops: (Drop & Wall)[] = [];
const films: Film[] = [];

export function attachSplash(el: HTMLCanvasElement | null) {
  canvas = el;
  ctx = el?.getContext("2d") ?? null;
  if (!el) { cancelAnimationFrame(frame); frame = 0; drops.length = 0; films.length = 0; }
}

function fit() {
  if (!canvas) return;
  dpr = Math.min(3, window.devicePixelRatio || 1);
  const w = Math.round(innerWidth * dpr);
  const h = Math.round(innerHeight * dpr);
  if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h; }
}

/**
 * @param x,y   bod dotyku na stěně (px ve viewportu)
 * @param nx,ny normála stěny dovnitř obrazovky
 * @param impact rychlost nárazu kolmo ke stěně (px/s)
 * @param slide  rychlost podél stěny (px/s) – nakloní korunku
 */
export function splash(x: number, y: number, nx: number, ny: number, impact: number, slide: number) {
  if (!canvas || !ctx) return;
  const strength = Math.min(1, (impact - 260) / 1500);
  if (strength <= 0) return;
  fit();
  const tx = -ny;
  const ty = nx;
  const wall = { nx, ny, d: x * nx + y * ny };
  const count = Math.min(MAX_DROPS - drops.length, 5 + Math.round(strength * 6));
  const lean = Math.max(-0.6, Math.min(0.6, slide / 1600));
  for (let i = 0; i < count; i++) {
    // korunka: kapky se rozprostřou do vějíře, krajní letí níž a dál podél stěny
    const spread = (i / Math.max(1, count - 1)) * 2 - 1 + (Math.random() - 0.5) * 0.35;
    const out = (300 + strength * 340) * (0.6 + Math.random() * 0.45) * (1 - Math.abs(spread) * 0.3);
    const side = (spread * 0.5 + lean) * out;
    drops.push({
      x: x + tx * spread * 10, y: y + ty * spread * 10,
      vx: nx * out + tx * side, vy: ny * out + ty * side,
      r: (2.2 + strength * 2.6) * (0.6 + Math.random() * 0.6) * (1 - Math.abs(spread) * 0.3),
      color: PALETTE[Math.floor(Math.random() * PALETTE.length)],
      age: 0, sink: 0, ...wall,
    });
  }
  films.push({ x, y, tx, ty, nx, ny, size: 12 + strength * 18, color: PALETTE[2], age: 0 });
  if (!frame) { last = performance.now(); frame = requestAnimationFrame(tick); }
}

function tick(now: number) {
  const c = ctx;
  if (!c || !canvas) { frame = 0; return; }
  const dt = Math.min(0.033, (now - last) / 1000);
  last = now;
  const glow = !document.documentElement.classList.contains("light");
  c.setTransform(dpr, 0, 0, dpr, 0, 0);
  c.clearRect(0, 0, canvas.width / dpr, canvas.height / dpr);
  c.lineCap = "round";

  // blána na stěně: roztečení podél stěny a stažení zpět
  for (let i = films.length - 1; i >= 0; i--) {
    const f = films[i];
    f.age += dt;
    const t = f.age / 0.55;
    if (t >= 1) { films.splice(i, 1); continue; }
    const spreadOut = 1 - (1 - Math.min(1, t * 2.2)) ** 3;
    const half = f.size * (0.6 + spreadOut * 0.9);
    const depth = Math.min(4, f.size * 0.18) * (1 - t) * (0.4 + spreadOut * 0.6);
    c.globalAlpha = 0.85 * (1 - t) ** 1.4;
    c.fillStyle = f.color;
    c.beginPath();
    c.ellipse(f.x, f.y, half, Math.max(0.5, depth), Math.atan2(f.ty, f.tx), 0, Math.PI * 2);
    c.fill();
  }

  for (let i = drops.length - 1; i >= 0; i--) {
    const d = drops[i];
    d.age += dt;
    d.vx -= d.nx * PULL * dt;
    d.vy -= d.ny * PULL * dt;
    const drag = 0.35 ** dt;
    d.vx *= drag;
    d.vy *= drag;
    d.x += d.vx * dt;
    d.y += d.vy * dt;
    // zpátky u stěny → vsákne se (rychle se zmenší), nevyletí za okraj
    const dist = d.x * d.nx + d.y * d.ny - d.d;
    if (dist < 0) { d.x -= d.nx * dist; d.y -= d.ny * dist; d.sink += dt * 9; }
    const fade = Math.max(0, 1 - Math.max(d.sink, d.age / LIFE));
    if (fade <= 0) { drops.splice(i, 1); continue; }
    const r = d.r * (0.35 + fade * 0.65);
    // kapka natažená ve směru letu (čím rychlejší, tím delší ocásek)
    const speed = Math.hypot(d.vx, d.vy);
    const stretch = Math.min(r * 3.2, speed * 0.018);
    const ex = speed > 1 ? (d.vx / speed) * stretch : 0;
    const ey = speed > 1 ? (d.vy / speed) * stretch : 0;
    c.strokeStyle = d.color;
    if (glow) {
      c.globalAlpha = 0.18 * fade;
      c.lineWidth = r * 4.2;
      c.beginPath(); c.moveTo(d.x - ex, d.y - ey); c.lineTo(d.x, d.y); c.stroke();
    }
    c.globalAlpha = Math.min(1, 0.25 + fade);
    c.lineWidth = r * 2;
    c.beginPath(); c.moveTo(d.x - ex, d.y - ey); c.lineTo(d.x + 0.01, d.y); c.stroke();
    // odlesk
    c.globalAlpha = 0.5 * fade;
    c.fillStyle = "#fff";
    c.beginPath(); c.arc(d.x - r * 0.3, d.y - r * 0.35, r * 0.32, 0, Math.PI * 2); c.fill();
  }
  c.globalAlpha = 1;

  if (drops.length || films.length) frame = requestAnimationFrame(tick);
  else { frame = 0; c.clearRect(0, 0, canvas.width / dpr, canvas.height / dpr); }
}
