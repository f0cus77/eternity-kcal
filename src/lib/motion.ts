// Pružiny pro Web Animations API. Animace transform/opacity přes element.animate() běží v kompozitoru,
// ne v JavaScriptu – nezdrží ji maskot ani jiná práce na hlavním vlákně.

interface SpringOptions {
  stiffness?: number;
  damping?: number;
  mass?: number;
}

export interface SpringTiming {
  duration: number;
  easing: string;
}

const cache = new Map<string, SpringTiming>();

const supportsLinear = () => {
  try { return CSS.supports("animation-timing-function", "linear(0, 1)"); } catch { return false; }
};

/** Pružina 0 → 1 převedená na CSS easing linear(...) a délku animace v ms. */
export function spring({ stiffness = 380, damping = 34, mass = 1 }: SpringOptions = {}): SpringTiming {
  const key = `${stiffness}/${damping}/${mass}`;
  const hit = cache.get(key);
  if (hit) return hit;

  // numerická simulace s jemným krokem, dokud se pružina neusadí
  const dt = 1 / 1000;
  let x = 0;
  let v = 0;
  let t = 0;
  const samples: number[] = [0];
  let calm = 0;
  let step = 0;
  while (t < 2) {
    const a = (stiffness * (1 - x) - damping * v) / mass;
    v += a * dt;
    x += v * dt;
    t += dt;
    step += 1;
    if (step % 10 === 0) samples.push(x);
    calm = Math.abs(1 - x) < 0.0015 && Math.abs(v) < 0.02 ? calm + dt : 0;
    if (calm > 0.03) break;
  }
  samples[samples.length - 1] = 1;
  const duration = Math.round(t * 1000);
  // linear() zvládne stovky bodů, ale stačí ~60
  const stepEvery = Math.max(1, Math.ceil(samples.length / 60));
  const points = samples.filter((_, index) => index % stepEvery === 0 || index === samples.length - 1);
  const easing = supportsLinear()
    ? `linear(${points.map((p) => Number(p.toFixed(4))).join(", ")})`
    : "cubic-bezier(.22, 1, .36, 1)";
  const timing = { duration, easing };
  cache.set(key, timing);
  return timing;
}

export const EASE_IN = "cubic-bezier(.4, 0, .9, .6)";
