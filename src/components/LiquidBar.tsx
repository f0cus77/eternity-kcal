import { useEffect, useRef } from "react";
import { useReducedMotion } from "framer-motion";

interface Props {
  /** 0–1 (víc = splněno) */
  value: number;
  label: string;
  /** zpoždění dolití po zapsání jídla, ať jde ruku v ruce s odrolováním čísla */
  delayMs?: number;
}

const EDGE_W = 14;
const EDGE_H = 16;
const POINTS = 9;
const FILL_TIMING = { duration: 900, easing: "cubic-bezier(.22, 1.18, .36, 1)", fill: "forwards" as const };

/**
 * Tekutý progress bar v barvách maskota. Kapalina se posouvá transformem (žádná animace šířky),
 * čelo tvoří vlnící se meniskus a při scrollu se kapalina přelije – meniskus se nakloní,
 * vlny zesílí a pružně se uklidní. Jedna requestAnimationFrame smyčka, jen když je bar vidět.
 * Přechod barev je přišpendlený k dráze (ne ke kapalině): čím víc naplněno, tím dál v přechodu je čelo.
 */
export default function LiquidBar({ value, label, delayMs = 0 }: Props) {
  const reduce = useReducedMotion();
  const root = useRef<HTMLDivElement>(null);
  const fill = useRef<HTMLDivElement>(null);
  const body = useRef<HTMLDivElement>(null);
  const grad = useRef<HTMLElement>(null);
  const progress = Math.max(0, Math.min(1, value));
  const full = value >= 1;

  // dolití: posun kapaliny (kompozitor), pružně s nepatrným přestřelem; přechod jede přesně opačně,
  // takže vůči dráze stojí
  useEffect(() => {
    const el = fill.current;
    const layer = grad.current;
    if (!el || !layer) return;
    const target = `translateX(${((progress - 1) * 100).toFixed(2)}%)`;
    const counter = `translateX(${((1 - progress) * 100).toFixed(2)}%)`;
    if (reduce) { el.style.transform = target; layer.style.transform = counter; return; }
    const from = getComputedStyle(el).transform;
    const fromCounter = getComputedStyle(layer).transform;
    [el, layer].forEach((node) => node.getAnimations().forEach((animation) => animation.cancel()));
    const timing = { ...FILL_TIMING, delay: delayMs };
    const animation = el.animate([{ transform: from === "none" ? "translateX(-100%)" : from }, { transform: target }], timing);
    const counterAnimation = layer.animate([{ transform: fromCounter === "none" ? "translateX(100%)" : fromCounter }, { transform: counter }], timing);
    animation.finished.then(() => {
      el.style.transform = target;
      layer.style.transform = counter;
      animation.cancel();
      counterAnimation.cancel();
    }, () => { /* nová hodnota */ });
  }, [progress, delayMs, reduce]);

  // hladina: vlnění menisku + přelévání při scrollu. Meniskus je ořez samotné kapaliny
  // (clip-path), takže přechod, lesk i proudění plynule pokračují až do špičky – žádný šev.
  useEffect(() => {
    const host = root.current;
    const liquid = body.current;
    if (!host || !liquid) return;
    let width = host.clientWidth;
    let state = { time: 0, lean: 0, amp: 0 };
    const draw = (time: number, lean: number, amp: number) => {
      state = { time, lean, amp };
      const pts: string[] = [];
      for (let i = 0; i <= POINTS; i++) {
        const y = (i / POINTS) * EDGE_H;
        const wave = Math.sin(time * 3.1 + i * 0.95) * amp + Math.sin(time * 1.7 - i * 0.6) * amp * 0.5;
        const x = 5 + wave + lean * ((y - EDGE_H / 2) / (EDGE_H / 2));
        pts.push(`${(width + Math.max(0.5, Math.min(EDGE_W - 0.5, x))).toFixed(2)} ${y.toFixed(2)}`);
      }
      liquid.style.clipPath = `path("M0 0 L${pts.join(" L")} L0 ${EDGE_H} Z")`;
    };
    const ro = new ResizeObserver(() => { width = host.clientWidth; draw(state.time, state.lean, state.amp); });
    ro.observe(host);
    if (reduce) { draw(0, 0, 0); return () => ro.disconnect(); }

    let frame = 0;
    let visible = true;
    let last = performance.now();
    let time = 0;
    let lean = 0;
    let leanV = 0;
    let slosh = 0;
    let lastScroll = window.scrollY;
    let lastScrollAt = performance.now();
    let flow = 0;

    const onScroll = () => {
      const now = performance.now();
      const dt = Math.max(8, now - lastScrollAt);
      const velocity = (window.scrollY - lastScroll) / dt; // px/ms
      lastScroll = window.scrollY;
      lastScrollAt = now;
      // kapalina se setrvačností zhoupne proti směru pohybu
      leanV -= Math.max(-6, Math.min(6, velocity * 9));
      slosh = Math.min(1, slosh + Math.abs(velocity) * 0.35);
    };

    const tick = (now: number) => {
      const dt = Math.min(0.05, (now - last) / 1000);
      last = now;
      if (visible) {
        time += dt * (1 + slosh * 1.6);
        // pružina náklonu: rychle se zhoupne, pak doznívá
        leanV += (-lean * 170 - leanV * 11) * dt;
        lean = Math.max(-4.5, Math.min(4.5, lean + leanV * dt));
        slosh *= 0.06 ** dt;
        flow += dt * (14 + slosh * 70);
        draw(time, lean, 0.7 + slosh * 1.8);
        host.style.setProperty("--flow", `${flow.toFixed(1)}px`);
      }
      frame = requestAnimationFrame(tick);
    };

    const io = new IntersectionObserver(([entry]) => { visible = entry.isIntersecting; }, { threshold: 0 });
    io.observe(host);
    window.addEventListener("scroll", onScroll, { passive: true });
    frame = requestAnimationFrame(tick);
    return () => {
      cancelAnimationFrame(frame);
      io.disconnect();
      ro.disconnect();
      window.removeEventListener("scroll", onScroll);
    };
  }, [reduce]);

  return (
    <div
      ref={root}
      className={full ? "liquid is-full" : progress <= 0 ? "liquid is-empty" : "liquid"}
      role="progressbar"
      aria-label={label}
      aria-valuemin={0}
      aria-valuemax={100}
      aria-valuenow={Math.round(Math.min(1, value) * 100)}
    >
      <div className="liquid__track">
        <div ref={fill} className="liquid__fill" style={{ transform: "translateX(-100%)" }}>
          <div ref={body} className="liquid__body">
            <span ref={grad} className="liquid__grad" style={{ transform: "translateX(100%)" }} />
            <i className="liquid__bubble" />
            <i className="liquid__bubble" />
            <i className="liquid__bubble" />
          </div>
        </div>
      </div>
    </div>
  );
}
