// Živý obrys maskota (převzato z Čmucha v Leady). Jedna requestAnimationFrame smyčka pro všechny bloby.
// Obrys = uzavřená křivka přes N bodů (Catmull-Rom → Bézier). Poloměr skládá tvarové módy, které se
// otáčí po obvodu různou rychlostí, jemné chvění bodů a dýchání. Tvar se nikdy přesně neopakuje.

export type Mood = "calm" | "progress" | "success" | "workout" | "loading" | "error";

const N = 14;
const SPEED = 1.35;
const AMP: Record<Mood, number> = { calm: 0.14, progress: 0.15, success: 0.19, workout: 0.17, loading: 0.17, error: 0.2 };
const TEMPO: Record<Mood, number> = { calm: 0.85, progress: 1, success: 1.6, workout: 1.15, loading: 1.4, error: 1 };

interface Blob {
  el: HTMLElement;
  paths: SVGPathElement[];
  eyes: SVGElement | null;
  seed: number;
  t: number;
  amp: number;
  ex: number;
  ey: number;
}

const blobs = new Set<Blob>();
const pointer = { x: -1, y: -1 };
export const reducedMotion = () => typeof matchMedia !== "undefined" && matchMedia("(prefers-reduced-motion: reduce)").matches;

function outline(b: Blob): string {
  const { t, seed: s } = b;
  const a = b.amp;
  const flow = 0.5 + 0.5 * Math.sin(t * 0.31 + s);
  const k2 = 0.3 + 0.32 * flow;
  const k3 = 0.36 - 0.2 * flow;
  const breathe = 1 + 0.035 * Math.sin(t * 1.05 + s * 0.7) * Math.min(1.6, b.amp / AMP.calm);
  const pts: [number, number][] = [];
  for (let i = 0; i < N; i++) {
    const th = (i / N) * Math.PI * 2 - Math.PI / 2;
    const wave =
      Math.sin(2 * th + t * 0.52 + s) * k2 +
      Math.sin(3 * th - t * 0.74 + s * 1.7) * k3 +
      Math.sin(4 * th + t * 0.97 + s * 2.3) * 0.14 +
      Math.sin(5 * th - t * 1.21 + s * 3.1) * 0.06 +
      Math.sin(t * 1.43 + s * 2.3 + i * 2.9) * 0.08;
    const r = 46 * breathe * (1 + a * wave);
    pts.push([Math.cos(th) * r, Math.sin(th) * r]);
  }
  let d = `M${pts[0][0].toFixed(2)} ${pts[0][1].toFixed(2)}`;
  for (let i = 0; i < N; i++) {
    const p0 = pts[(i - 1 + N) % N];
    const p1 = pts[i];
    const p2 = pts[(i + 1) % N];
    const p3 = pts[(i + 2) % N];
    d += `C${(p1[0] + (p2[0] - p0[0]) / 6).toFixed(2)} ${(p1[1] + (p2[1] - p0[1]) / 6).toFixed(2)} ${(p2[0] - (p3[0] - p1[0]) / 6).toFixed(2)} ${(p2[1] - (p3[1] - p1[1]) / 6).toFixed(2)} ${p2[0].toFixed(2)} ${p2[1].toFixed(2)}`;
  }
  return `${d}Z`;
}

/** Kam se mají oči dívat: data-look="x,y" (−1…1) má přednost, pak [data-eye-target], pak kurzor. */
function lookTarget(b: Blob, r: DOMRect): [number, number] {
  const forced = b.el.dataset.look;
  if (forced) {
    const [x, y] = forced.split(",").map(Number);
    return [x || 0, y || 0];
  }
  const selector = b.el.dataset.eyeTarget;
  if (selector) {
    const target = document.querySelector(selector);
    const tr = target?.getBoundingClientRect();
    if (tr && tr.width > 0 && tr.bottom > 0 && tr.top < innerHeight) {
      const dx = tr.left + tr.width / 2 - (r.left + r.width / 2);
      const dy = tr.top + tr.height / 2 - (r.top + r.height / 2);
      const len = Math.hypot(dx, dy) || 1;
      return [dx / len, dy / len];
    }
  }
  if (pointer.x >= 0) {
    return [
      Math.max(-1, Math.min(1, (pointer.x - (r.left + r.width / 2)) / 420)),
      Math.max(-1, Math.min(1, (pointer.y - (r.top + r.height / 2)) / 420)),
    ];
  }
  return [0, 0];
}

let last = 0;
let running = false;

function tick(now: number) {
  const dt = Math.min(0.05, (now - last) / 1000);
  last = now;
  const vh = innerHeight;
  for (const b of blobs) {
    // schovaný maskot (pod otevřeným oknem) se nepřepočítává – ať okno animuje bez konkurence
    if (b.el.dataset.paused) continue;
    const r = b.el.getBoundingClientRect();
    if (r.bottom < -40 || r.top > vh + 40 || r.width === 0) continue;
    const mood = (b.el.dataset.mood as Mood) || "calm";
    // data-excite (0–1) nastavuje dock podle rychlosti a doznívání: obrys se víc a rychleji vlní
    const excite = Number(b.el.dataset.excite) || 0;
    const targetAmp = (AMP[mood] ?? AMP.calm) + excite * 0.13;
    b.amp += (targetAmp - b.amp) * Math.min(1, dt * (targetAmp > b.amp ? 9 : 3));
    b.t += dt * SPEED * (TEMPO[mood] ?? 1) * (1 + excite * 1.3);
    const d = outline(b);
    for (const p of b.paths) p.setAttribute("d", d);

    if (b.eyes) {
      const [tx, ty] = lookTarget(b, r);
      const k = 1 - 0.0004 ** dt;
      b.ex += (tx - b.ex) * k;
      b.ey += (ty - b.ey) * k;
      b.eyes.style.transform = `translate(${(b.ex * 9).toFixed(2)}%, ${(b.ey * 7).toFixed(2)}%)`;
    }
  }
  if (blobs.size) requestAnimationFrame(tick);
  else running = false;
}

if (typeof window !== "undefined") {
  addEventListener("pointermove", (event) => {
    if (event.pointerType === "mouse") {
      pointer.x = event.clientX;
      pointer.y = event.clientY;
    }
  }, { passive: true });
}

/** Zaregistruje blob do společné smyčky; vrací odregistrování. */
export function registerBlob(el: HTMLElement): () => void {
  const b: Blob = {
    el,
    paths: [...el.querySelectorAll<SVGPathElement>(".b-shape path:not([data-static])")],
    eyes: el.querySelector<SVGElement>(".b-eyes"),
    seed: Math.random() * 100,
    t: Math.random() * 50,
    amp: AMP.calm,
    ex: 0,
    ey: 0,
  };
  const d = outline(b);
  b.paths.forEach((p) => p.setAttribute("d", d));
  if (reducedMotion()) return () => {};
  blobs.add(b);
  if (!running) {
    running = true;
    last = performance.now();
    requestAnimationFrame(tick);
  }
  return () => { blobs.delete(b); };
}

type SquashKind = "poke" | "hop" | "feed" | "nudge" | "settle";

/** Želé pohyb těla: šťouchnutí, radostný poskok, „snědl jsem to“, jemné připomenutí. */
export function squash(el: HTMLElement | null, kind: SquashKind = "poke") {
  if (!el || reducedMotion()) return;
  const frames: Record<SquashKind, Keyframe[]> = {
    poke: [
      { transform: "scale(1, 1)" },
      { transform: "scale(1.16, .84)", offset: 0.25 },
      { transform: "scale(.91, 1.1)", offset: 0.55 },
      { transform: "scale(1.03, .97)", offset: 0.8 },
      { transform: "scale(1, 1)" },
    ],
    hop: [
      { transform: "translateY(0) scale(1, 1)" },
      { transform: "translateY(4%) scale(1.14, .86)", offset: 0.16 },
      { transform: "translateY(-34%) scale(.9, 1.12)", offset: 0.45 },
      { transform: "translateY(3%) scale(1.12, .88)", offset: 0.72 },
      { transform: "translateY(0) scale(1, 1)" },
    ],
    feed: [
      { transform: "scale(1, 1)" },
      { transform: "scale(1.24, 1.2)", offset: 0.35 },
      { transform: "scale(.94, .96)", offset: 0.65 },
      { transform: "scale(1.03, 1.02)", offset: 0.85 },
      { transform: "scale(1, 1)" },
    ],
    // měkké dosednutí po návratu z okna
    settle: [
      { transform: "scale(1.035, .955)" },
      { transform: "scale(.99, 1.015)", offset: 0.55 },
      { transform: "scale(1, 1)" },
    ],
    nudge: [
      { transform: "rotate(0) scale(1)" },
      { transform: "rotate(-7deg) scale(1.05, .96)", offset: 0.3 },
      { transform: "rotate(5deg) scale(.98, 1.03)", offset: 0.6 },
      { transform: "rotate(0) scale(1)" },
    ],
  };
  const duration = kind === "hop" ? 760 : kind === "feed" ? 720 : kind === "settle" ? 280 : 620;
  el.animate(frames[kind], { duration, easing: kind === "settle" ? "cubic-bezier(.2,.8,.3,1)" : "cubic-bezier(.3,1.2,.5,1)" });
}
