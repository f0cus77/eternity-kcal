// Liquid morph maskot ↔ okno „Zapsat jídlo“ (iOS styl).
//
// Princip: neškáluje se žádná kopie okna. Skutečné okno (se skutečným rozmazáním skla) je od začátku
// ve finální velikosti a odkrývá se ořezem `clip-path: inset(… round …)`, který začíná v obrysu maskota.
// Obsah se tak nikdy nedeformuje; jen se objeví z rozmazání. Uvnitř okna leží tekutá „hmota“
// (gradient maskota s maskou dvou otvorů), která ustupuje k okrajům. Kopie živého maskota leží nahoře
// a na začátku/konci zajišťuje, že je vidět přesně ten maskot, ne kulatý blob.
//
// Tempo z pružin (stiffness/damping/mass jako ve Framer Motion), vzorkované do klíčových snímků
// Web Animations API – běží v kompozitoru, nezávisle na JavaScriptu.

export interface MorphParts {
  /** skutečné okno (.sheet) – ořez */
  sheet: HTMLElement;
  /** nosič okna – jemné přetažení velikosti */
  frame: HTMLElement;
  /** hlavička a tělo okna – rozmazání/průhlednost, nikdy škálování */
  content: HTMLElement[];
  /** tekutá hmota uvnitř okna */
  skin: HTMLElement;
  /** kopie živého maskota (fixed, nad oknem) */
  clone: HTMLElement;
  /** samostatná vrstva stínu okna – ořez ji neschovává, jen se rozsvítí */
  shadow: HTMLElement;
}

interface SpringOptions { stiffness: number; damping: number; mass: number }

// otevření – geometrie ořezu: téměř kritická pružina, doběhne měkce do okrajů okna (přestřel by se
// o okraj okna tvrdě zarazil). Viditelný přestřel dělá až dosednutí nosiče (viz morphOpen).
const OPEN_SPRING: SpringOptions = { stiffness: 540, damping: 41, mass: 0.72 };
// zavření: téměř kritické tlumení, žádný dokmit (≈ 269 ms)
const CLOSE_SPRING: SpringOptions = { stiffness: 560, damping: 40, mass: 0.7 };
/** celé otevření = doběh pružiny ořezu (bez dosednutí panelu) */
const OPEN_TOTAL_MS = 290;
const SAMPLES = 40;
const RADIUS = 32;
/** výplň u maskota je o kus menší než on – celá se schová uvnitř jeho siluety */
const INSET = 0.82;
// organický obrys bloba v % aktuálního obdélníku (vodorovně, svisle)
const BLOB_H = [50, 50, 47, 53];
const BLOB_V = [56, 52, 48, 44];
const SOLID = -25;
const GONE = 112;

const clamp01 = (value: number) => Math.min(1, Math.max(0, value));
const lerp = (a: number, b: number, t: number) => a + (b - a) * t;
const smooth = (t: number) => t * t * (3 - 2 * t);
const span = (t: number, a: number, b: number) => clamp01((t - a) / (b - a));

/** Simulace pružiny 0 → 1; vrací délku do usazení a průběh x(t) pro t ∈ 0..1 té délky. */
function springCurve({ stiffness, damping, mass }: SpringOptions) {
  const dt = 1 / 2000;
  const xs: number[] = [0];
  let x = 0;
  let v = 0;
  let time = 0;
  let calm = 0;
  while (time < 1.5) {
    v += ((stiffness * (1 - x) - damping * v) / mass) * dt;
    x += v * dt;
    time += dt;
    xs.push(x);
    // vizuálně usazeno: do 0,8 % cíle a skoro bez rychlosti (zbytek dlouhého dojezdu oko nevidí)
    calm = Math.abs(1 - x) < 0.008 && Math.abs(v) < 0.15 ? calm + dt : 0;
    if (calm > 0.008) break;
  }
  const at = (t: number) => {
    if (t <= 0) return 0;
    if (t >= 1) return 1;
    const f = t * (xs.length - 1);
    const i = Math.floor(f);
    return lerp(xs[i], xs[Math.min(xs.length - 1, i + 1)], f - i);
  };
  return { duration: Math.round(time * 1000), at };
}

const OPEN = springCurve(OPEN_SPRING);
const CLOSE = springCurve(CLOSE_SPRING);
export const MORPH_OPEN_MS = OPEN_TOTAL_MS;
export const MORPH_CLOSE_MS = CLOSE.duration;

const shrink = (rect: DOMRect, factor: number) => {
  const w = rect.width * factor;
  const h = rect.height * factor;
  return new DOMRect(rect.left + (rect.width - w) / 2, rect.top + (rect.height - h) / 2, w, h);
};

interface Geometry { box: DOMRect; start: DOMRect; mascot: DOMRect }

/** Ořez okna pro průběh: pv = výška (svisle), ph = šířka (vodorovně), q = jak moc je tvar ještě blob. */
function clipAt(g: Geometry, pv: number, ph: number, q: number) {
  const { box, start } = g;
  // pojistka: ořez nikdy nepřesáhne okraj okna
  const top = Math.max(0, lerp(start.top - box.top, 0, pv));
  const bottom = Math.max(0, lerp(box.bottom - start.bottom, 0, pv));
  const left = Math.max(0, lerp(start.left - box.left, 0, ph));
  const right = Math.max(0, lerp(box.right - start.right, 0, ph));
  const w = box.width - left - right;
  const h = box.height - top - bottom;
  const radius = RADIUS;
  const hr = BLOB_H.map((p) => lerp(radius, (p / 100) * w, q).toFixed(1));
  const vr = BLOB_V.map((p) => lerp(radius, (p / 100) * h, q).toFixed(1));
  return {
    clip: `inset(${top.toFixed(1)}px ${right.toFixed(1)}px ${bottom.toFixed(1)}px ${left.toFixed(1)}px round ${hr.map((r) => `${r}px`).join(" ")} / ${vr.map((r) => `${r}px`).join(" ")})`,
    rect: new DOMRect(box.left + left, box.top + top, w, h),
  };
}

/** Kopie maskota sleduje odkrytou plochu: výplň je vždy INSET × kopie, takže nikde nevykoukne okraj. */
function cloneTransform(g: Geometry, rect: DOMRect, press: number, tilt: number) {
  const sx = rect.width / INSET / g.mascot.width;
  const sy = rect.height / INSET / g.mascot.height;
  const dx = rect.left + rect.width / 2 - (g.mascot.left + g.mascot.width / 2);
  const dy = rect.top + rect.height / 2 - (g.mascot.top + g.mascot.height / 2);
  // zmáčknutí při klepnutí (scaleX 1,05, scaleY 0,92) se uvolní do růstu
  const px = 1 + 0.05 * press;
  const py = 1 - 0.08 * press;
  return `translate(${dx.toFixed(2)}px, ${dy.toFixed(2)}px) scale(${(sx * px).toFixed(4)}, ${(sy * py).toFixed(4)}) rotate(${tilt.toFixed(2)}deg)`;
}

const setRect = (el: HTMLElement, rect: DOMRect) => {
  Object.assign(el.style, { left: `${rect.left}px`, top: `${rect.top}px`, width: `${rect.width}px`, height: `${rect.height}px`, display: "block" });
};

/** Přesná kopie živého maskota (stejný obrys, lesk, oči i fáze záře/mrkání). Vrací jeho náklon. */
function cloneMascot(parts: MorphParts, mascotRoot: Element | null, mascot: DOMRect): number {
  parts.clone.replaceChildren();
  setRect(parts.clone, mascot);
  if (!mascotRoot) return 0;
  const button = mascotRoot.closest(".dock-button");
  const transform = button ? getComputedStyle(button).transform : "none";
  const matrix = new DOMMatrixReadOnly(transform === "none" ? undefined : transform);
  const tilt = (Math.atan2(matrix.b, matrix.a) * 180) / Math.PI;
  const copy = mascotRoot.cloneNode(true) as HTMLElement;
  copy.removeAttribute("data-paused");
  Object.assign(copy.style, { width: "100%", height: "100%", aspectRatio: "auto" });
  parts.clone.appendChild(copy);
  const source = [...mascotRoot.querySelectorAll(".b-halo, .blink, .blink-confused")];
  const target = [...copy.querySelectorAll(".b-halo, .blink, .blink-confused")];
  source.forEach((el, index) => {
    const time = el.getAnimations()[0]?.currentTime;
    const twin = target[index]?.getAnimations()[0];
    if (twin && typeof time === "number") { twin.currentTime = time; twin.pause(); }
  });
  return tilt;
}

const sampled = (fn: (t: number) => Keyframe): Keyframe[] =>
  Array.from({ length: SAMPLES + 1 }, (_, index) => ({ ...fn(index / SAMPLES), offset: index / SAMPLES }));

const keys = (prop: string, points: Array<[number, string | number]>, easing = "linear"): Keyframe[] =>
  points.map(([offset, value]) => ({ offset, [prop]: value, easing }));

const HOLE_EASE = "cubic-bezier(.4, 0, .25, 1)";

/** Otevření: maskot → okno. */
export function morphOpen(parts: MorphParts, mascotRoot: Element | null, mascot: DOMRect, box: DOMRect): Animation {
  const tilt = cloneMascot(parts, mascotRoot, mascot);
  const g: Geometry = { box, start: shrink(mascot, INSET), mascot };
  const duration = OPEN_TOTAL_MS;
  const timing = { duration, fill: "both" as const, easing: "linear" };
  const ms = (value: number) => value / duration; // absolutní čas → podíl
  // prvních ~25 % vede výška (svislá kapka), šířka se přidá rychle mezi 25–65 %.
  // Bez dosednutí: okno se rozvine a rovnou stojí (žádný přestřel ani poskok).
  const pv = (t: number) => OPEN.at(Math.min(1, t * 1.22));
  const ph = (t: number) => OPEN.at(span(t, 0.1, 1));
  const q = (t: number) => 1 - smooth(span(t, 0.12, 0.82));

  const clip = parts.sheet.animate(sampled((t) => ({ clipPath: clipAt(g, pv(t), ph(t), q(t)).clip })), timing);
  parts.clone.animate(sampled((t) => ({ transform: cloneTransform(g, clipAt(g, pv(t), ph(t), q(t)).rect, 1 - smooth(span(t, 0, ms(55))), tilt) })), timing);
  // barva maskota je pryč rychle (≈ 37–72 ms): oči se rozmažou a kopie i hmota zmizí dřív,
  // než se kapka rozvine do panelu – dál roste už jen sklo okna
  parts.clone.animate([
    { offset: 0, opacity: 1, filter: "blur(0px)" },
    { offset: ms(37), opacity: 1, filter: "blur(0px)" },
    { offset: ms(72), opacity: 0, filter: "blur(6px)" },
    { offset: 1, opacity: 0, filter: "blur(6px)" },
  ], timing);
  parts.skin.animate(keys("opacity", [[0, 1], [ms(37), 1], [ms(72), 0], [1, 0]], "ease-out"), timing);
  // obsah: od 32 % z rozmazání a posunu, v 72 % ostrý – při dosednutí odskočí s panelem jako jeden objekt
  parts.content.forEach((el) => el.animate([
    { offset: 0, opacity: 0, filter: "blur(12px)", transform: "translateY(8px)" },
    { offset: 0.32, opacity: 0, filter: "blur(12px)", transform: "translateY(8px)", easing: "cubic-bezier(.2, .8, .3, 1)" },
    { offset: 0.72, opacity: 1, filter: "blur(0px)", transform: "translateY(0)" },
    { offset: 1, opacity: 1, filter: "blur(0px)", transform: "translateY(0)" },
  ], timing));
  // stín okna se rozsvítí samostatně, až je okno skoro celé odkryté
  parts.shadow.animate(keys("opacity", [[0, 0], [0.62, 0], [0.82, 1], [1, 1]], "ease-out"), timing);
  return clip;
}

/** Zavření: okno → maskot. Není to obrácené otevření: obsah zmizí hned, šířka se stahuje dřív než výška. */
export function morphClose(parts: MorphParts, mascotRoot: Element | null, mascot: DOMRect, box: DOMRect): Animation {
  const tilt = cloneMascot(parts, mascotRoot, mascot);
  const g: Geometry = { box, start: shrink(mascot, INSET), mascot };
  const duration = CLOSE.duration;
  const timing = { duration, fill: "both" as const, easing: "linear" };
  // m = 1 okno, 0 maskot; šířka se smršťuje o něco rychleji → svislá kapka
  const ph = (t: number) => 1 - CLOSE.at(Math.min(1, t * 1.2));
  const pv = (t: number) => 1 - CLOSE.at(span(t, 0.06, 1));
  const q = (t: number) => smooth(span(t, 0.3, 0.92));

  const clip = parts.sheet.animate(sampled((t) => ({ clipPath: clipAt(g, pv(t), ph(t), q(t)).clip })), timing);
  parts.shadow.animate(keys("opacity", [[0, 1], [0.18, 0], [1, 0]], "ease-out"), timing);
  parts.clone.animate(sampled((t) => ({ transform: cloneTransform(g, clipAt(g, pv(t), ph(t), q(t)).rect, 0, tilt) })), timing);
  // oči až po 72 %
  parts.clone.animate([
    { offset: 0, opacity: 0, filter: "blur(6px)" },
    { offset: 0.72, opacity: 0, filter: "blur(6px)" },
    { offset: 0.9, opacity: 1, filter: "blur(0px)" },
    { offset: 1, opacity: 1, filter: "blur(0px)" },
  ], timing);
  // hmota se plíží z okrajů dovnitř a pohltí sklo
  parts.skin.animate(keys("--hole-a", [[0, `${GONE}%`], [0.1, `${GONE}%`], [0.48, "50%"], [0.8, `${SOLID}%`], [1, `${SOLID}%`]], HOLE_EASE), timing);
  parts.skin.animate(keys("--hole-b", [[0, `${GONE}%`], [0.16, `${GONE}%`], [0.54, "46%"], [0.86, `${SOLID}%`], [1, `${SOLID}%`]], HOLE_EASE), timing);
  // obsah zmizí v prvních 20 % přes rozmazání
  parts.content.forEach((el) => el.animate([
    { offset: 0, opacity: 1, filter: "blur(0px)" },
    { offset: 0.2, opacity: 0, filter: "blur(8px)" },
    { offset: 1, opacity: 0, filter: "blur(8px)" },
  ], timing));
  return clip;
}

/** Zrušit všechny animace morfu a vrátit okno do klidu (bez ořezu). */
export function morphReset(parts: MorphParts) {
  [parts.sheet, parts.frame, parts.skin, parts.clone, parts.shadow, ...parts.content].forEach((el) => el.getAnimations().forEach((animation) => animation.cancel()));
  parts.clone.replaceChildren();
  parts.clone.style.display = "none";
  // okno v klidu kreslí svůj stín samo; samostatná vrstva je jen pro dobu morfu
  parts.shadow.style.display = "none";
  parts.sheet.style.boxShadow = "";
}

/**
 * Připraví vrstvu stínu přesně pod okno (stejná poloha i posun z tažení) a oknu po dobu morfu
 * vypne vlastní vnější stín – ořez by ho jinak usekl a po skončení by naskočil skokem.
 */
export function morphShadow(parts: MorphParts) {
  const { sheet, shadow } = parts;
  Object.assign(shadow.style, {
    left: `${sheet.offsetLeft}px`,
    top: `${sheet.offsetTop}px`,
    width: `${sheet.offsetWidth}px`,
    height: `${sheet.offsetHeight}px`,
    transform: getComputedStyle(sheet).transform === "none" ? "" : getComputedStyle(sheet).transform,
    display: "block",
  });
  sheet.style.boxShadow = "inset 0 1px 0 var(--glass-highlight)";
}
