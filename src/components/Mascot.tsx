import { forwardRef, useEffect, useId, useImperativeHandle, useLayoutEffect, useRef, useState, type MouseEvent, type PointerEvent } from "react";
import { motion, useReducedMotion } from "framer-motion";

import { registerBlob, squash, type Mood } from "@/lib/blob";
import { hasNativeMascot, isNative, onNativeMascot, syncNativeMascot } from "@/lib/native";
import { attachSplash, splash } from "@/lib/splash";

export type MascotState = Mood;

function Shape({ id }: { id: string }) {
  return (
    <svg className="b-shape" viewBox="-50 -50 100 100" aria-hidden="true">
      <defs>
        {/* západ slunce z loga GTA VI: modrá nahoře vpravo → oranžová dole vlevo */}
        <linearGradient id={`${id}c`} x1=".9" y1=".05" x2=".1" y2=".95">
          <stop offset="0" stopColor="var(--c-a)" />
          <stop offset=".28" stopColor="var(--c-b)" />
          <stop offset=".52" stopColor="var(--c-c)" />
          <stop offset=".76" stopColor="var(--c-d)" />
          <stop offset="1" stopColor="var(--c-e)" />
        </linearGradient>
        <radialGradient id={`${id}i`} cx="6%" cy="64%" r="50%">
          <stop offset="0" stopColor="var(--c-iri)" stopOpacity=".5" />
          <stop offset="1" stopColor="var(--c-iri)" stopOpacity="0" />
        </radialGradient>
        <radialGradient id={`${id}k`} cx="44%" cy="56%" r="52%">
          <stop offset="0" stopColor="var(--c-core)" stopOpacity=".38" />
          <stop offset=".6" stopColor="var(--c-core)" stopOpacity=".18" />
          <stop offset="1" stopColor="var(--c-core)" stopOpacity="0" />
        </radialGradient>
        <linearGradient id={`${id}r`} x1="0" y1="0" x2="1" y2="1">
          <stop offset="0" stopColor="#fff4ec" />
          <stop offset=".55" stopColor="var(--c-rim)" />
          <stop offset="1" stopColor="var(--c-rim2)" />
        </linearGradient>
        <radialGradient id={`${id}s`} cx="46%" cy="12%" r="42%">
          <stop offset="0" stopColor="#fff" stopOpacity=".7" />
          <stop offset=".55" stopColor="#fff" stopOpacity=".18" />
          <stop offset="1" stopColor="#fff" stopOpacity="0" />
        </radialGradient>
        <filter id={`${id}rb`} x="-25%" y="-25%" width="150%" height="150%">
          <feGaussianBlur stdDeviation="1.8" />
        </filter>
        <clipPath id={`${id}clip`}>
          <path />
        </clipPath>
      </defs>
      <path fill={`url(#${id}c)`} />
      <path fill={`url(#${id}i)`} className="b-iri" />
      <path fill={`url(#${id}k)`} />
      <g clipPath={`url(#${id}clip)`}>
        <path fill="none" stroke={`url(#${id}r)`} strokeWidth="6" filter={`url(#${id}rb)`} />
        <path fill={`url(#${id}s)`} />
      </g>
      <ellipse cx="-19" cy="-25" rx="5.5" ry="2.6" transform="rotate(-30 -19 -25)" fill="#fff" opacity=".72" />
    </svg>
  );
}

function Eyes({ id }: { id: string }) {
  return (
    <svg className="b-eyes" viewBox="0 0 100 100" aria-hidden="true" style={{ ["--eg" as string]: `url(#${id}eg)` }}>
      <defs>
        <filter id={`${id}eg`} x="-80%" y="-50%" width="260%" height="200%">
          <feGaussianBlur in="SourceGraphic" stdDeviation="4.2" result="b" />
          <feMerge>
            <feMergeNode in="b" />
            <feMergeNode in="b" />
            <feMergeNode in="SourceGraphic" />
          </feMerge>
        </filter>
      </defs>
      <g className="e e-open">
        <g className="blink">
          <rect x="24" y="30" width="21" height="34" rx="10.5" />
          <rect x="55" y="30" width="21" height="34" rx="10.5" />
        </g>
      </g>
      <g className="e e-happy">
        <path d="M25 54 Q34.5 37 44 54 M56 54 Q65.5 37 75 54" />
      </g>
      <g className="e e-loading">
        <circle className="d1" cx="33" cy="48" r="7" />
        <circle className="d2" cx="50" cy="48" r="7" />
        <circle className="d3" cx="67" cy="48" r="7" />
      </g>
      <g className="e e-error">
        <g className="blink-confused">
          <rect x="25" y="34" width="19" height="27" rx="9.5" />
          <rect x="57" y="27" width="19" height="36" rx="9.5" />
        </g>
      </g>
    </svg>
  );
}

export interface MascotHandle {
  body: HTMLDivElement | null;
  root: HTMLDivElement | null;
}

interface MascotProps {
  mood?: Mood;
  size: number;
  eyeTarget?: string;
  className?: string;
}

/** Krystalový blob s očima. Emoce jen tvarem a očima, žádný text. */
export const Mascot = forwardRef<MascotHandle, MascotProps>(function Mascot({ mood = "calm", size, eyeTarget, className = "" }, ref) {
  const id = useId().replace(/:/g, "");
  const root = useRef<HTMLDivElement>(null);
  const body = useRef<HTMLDivElement>(null);

  useImperativeHandle(ref, () => ({ get body() { return body.current; }, get root() { return root.current; } }), []);
  useEffect(() => (root.current ? registerBlob(root.current) : undefined), []);

  return (
    <div
      ref={root}
      className={`blob ${className}`}
      data-mood={mood}
      data-eye-target={eyeTarget}
      style={{ ["--size" as string]: `${size}px` }}
      aria-hidden="true"
    >
      <span className="b-halo" />
      <div className="b-body" ref={body}>
        <Shape id={id} />
        <Eyes id={id} />
      </div>
    </div>
  );
});

export default Mascot;

interface MascotDockProps {
  mood: Mood;
  hidden: boolean;
  onOpen: () => void;
  fedPulse: number;
  eyeTarget?: string;
  /** studený start: maskot začne velký uprostřed (navazuje na splash) a sám dopluje do docku */
  intro?: boolean;
  onIntroDone?: () => void;
  /** maskot se mění v okno: schovat okamžitě (bez doznění), převezme ho morf */
  morph?: boolean;
}

type Phase = "intro" | "fly" | "home" | "drag" | "free" | "return";

const TAP_SLOP = 8;
const HALF = 40;
const INTRO_SCALE = 190 / 78;
const INTRO_HOLD = 0.65;

let safeTopPx = -1;
function safeTop() {
  if (safeTopPx >= 0) return safeTopPx;
  const probe = document.createElement("div");
  probe.style.cssText = "position:fixed;top:0;height:0;padding-top:env(safe-area-inset-top,0px);visibility:hidden";
  document.body.appendChild(probe);
  safeTopPx = probe.offsetHeight;
  probe.remove();
  return safeTopPx;
}

/**
 * Maskot jako hlavní ovládací prvek. Vlastní fyzika „ve vodě“:
 * táhne se za prstem se zpožděním, natahuje se ve směru pohybu, po puštění pluje setrvačností,
 * odrazí se od okrajů a pak vlnovkou připlave zpátky do docku. V docku se jemně vznáší.
 */
export function MascotDock(props: MascotDockProps) {
  // iOS appka kreslí maskota nativně (SwiftUI, sklo, morph do okna); web jen posílá stav.
  // Starší build nativního maskota nemá → web kreslí svého jako dřív.
  const [mode, setMode] = useState<"pending" | "native" | "web">(hasNativeMascot() ? "native" : isNative() ? "pending" : "web");
  const { mood, hidden, fedPulse, eyeTarget, intro = false } = props;
  const handlers = useRef(props);
  handlers.current = props;

  useEffect(() => {
    if (mode === "web") return;
    const eyeEl = eyeTarget ? document.querySelector<HTMLElement>(eyeTarget) : null;
    const r = eyeEl?.getBoundingClientRect();
    const eye = r && r.width > 0 ? { x: r.left + scrollX, y: r.top + scrollY, w: r.width, h: r.height } : undefined;
    let alive = true;
    syncNativeMascot({ mood, hidden, intro, eye, feed: fedPulse }).then((ok) => {
      if (alive && mode === "pending") setMode(ok ? "native" : "web");
    });
    return () => { alive = false; };
  }, [mode, mood, hidden, fedPulse, eyeTarget, intro]);

  useEffect(() => {
    if (mode !== "native") return;
    const offTap = onNativeMascot("mascotTap", () => { if (!handlers.current.hidden) handlers.current.onOpen(); });
    const offIntro = onNativeMascot("mascotIntroDone", () => handlers.current.onIntroDone?.());
    return () => { offTap(); offIntro(); };
  }, [mode]);

  if (mode === "web") return <WebMascotDock {...props} />;
  // prázdná kotva zůstává: podle ní nativní sklo ví, kde maskot sedí
  return (
    <div className="dock-layer">
      <div className="dock-scrim" />
      <div className="dock-anchor" aria-hidden="true" />
    </div>
  );
}

function WebMascotDock({ mood, hidden, onOpen, fedPulse, eyeTarget, intro = false, onIntroDone, morph = false }: MascotDockProps) {
  const pendingFeed = useRef(false);
  const wasMorph = useRef(morph);
  // po morfu zpět do maskota se dock ukáže okamžitě (bez prolínání) – jinak by na chvíli
  // byly vidět dva poloprůhlední maskoti a záře by problikla
  useLayoutEffect(() => {
    const el = anchor.current;
    if (el && wasMorph.current && !morph) {
      el.style.transition = "none";
      // kopie z morfu musí zmizet ve stejném snímku, kdy se dock ukáže (jinak dvojitá záře)
      window.dispatchEvent(new Event("eternity:dock-shown"));
      // výběžek se stáhl do maskota – jedno měkké dosednutí (pokud nečeká „nafouknutí“ po jídle)
      if (!pendingFeed.current) squash(mascot.current?.body ?? null, "settle");
      requestAnimationFrame(() => requestAnimationFrame(() => { el.style.transition = ""; }));
    }
    wasMorph.current = morph;
  }, [morph]);
  const reduce = useReducedMotion();
  const mascot = useRef<MascotHandle>(null);
  const anchor = useRef<HTMLDivElement>(null);
  const button = useRef<HTMLButtonElement>(null);
  const floater = useRef<HTMLDivElement>(null);
  const lastMood = useRef<Mood>(mood);
  const paused = useRef(false);
  const introDone = useRef(onIntroDone);
  introDone.current = onIntroDone;
  const [held, setHeld] = useState(false);

  const sim = useRef({
    phase: "home" as Phase,
    x: 0, y: 0, vx: 0, vy: 0,
    scale: 1, vs: 0, introT: 0, homeT: 0,
    tx: 0, ty: 0,
    grabX: 0, grabY: 0, homeX: 0, homeY: 0,
    startX: 0, startY: 0, pointerId: -1, moved: false, suppressClick: false,
    slowFor: 0, freeFor: 0, clock: 0,
    strain: { xx: 0, yy: 0, xy: 0 },
    strainV: { xx: 0, yy: 0, xy: 0 },
  });

  // úvod: ještě před prvním vykreslením posadit maskota doprostřed ve velikosti splashe
  useLayoutEffect(() => {
    if (!intro) return;
    if (reduce) { introDone.current?.(); return; }
    const home = anchor.current?.getBoundingClientRect();
    if (!home) return;
    const s = sim.current;
    Object.assign(s, { phase: "intro", x: 0, y: innerHeight / 2 - (home.top + home.height / 2), vx: 0, vy: 0, scale: INTRO_SCALE, vs: 0, introT: 0 });
    if (button.current) button.current.style.transform = `translate3d(0px, ${s.y.toFixed(2)}px, 0) scale(${INTRO_SCALE})`;
  }, []);

  // pojistka z App (úvod ukončen časovačem): když smyčka nestihla doplout, maskot skočí domů
  useEffect(() => {
    const s = sim.current;
    if (intro || (s.phase !== "intro" && s.phase !== "fly")) return;
    Object.assign(s, { phase: "home", x: 0, y: 0, vx: 0, vy: 0, scale: 1, vs: 0 });
    if (button.current) button.current.style.transform = "";
  }, [intro]);

  const bounds = () => {
    const s = sim.current;
    // horní stěna těsně pod výřezem / stavovým řádkem, ať se maskot (a šplouchnutí) odrazí opravdu o okraj
    const top = safeTop() + 6;
    return {
      minX: HALF + 6 - s.homeX, maxX: innerWidth - HALF - 6 - s.homeX,
      minY: top + HALF - s.homeY, maxY: innerHeight - HALF - 6 - s.homeY,
    };
  };

  // jedna smyčka pro pohyb docku
  useEffect(() => {
    if (reduce) return;
    let frame = 0;
    let last = performance.now();
    const step = (now: number) => {
      const dt = Math.min(0.033, (now - last) / 1000);
      last = now;
      const s = sim.current;
      if (paused.current) { frame = requestAnimationFrame(step); return; }
      s.clock += dt;

      if (s.phase === "intro") {
        s.introT += dt;
        if (s.introT >= INTRO_HOLD) s.phase = "fly";
      } else if (s.phase === "fly") {
        // stejná pružina pro polohu i velikost → maskot se plynule zmenšuje, jak klesá do docku
        const K = 240;
        const C = 30;
        s.vx += (-s.x * K - s.vx * C) * dt;
        s.vy += (-s.y * K - s.vy * C) * dt;
        s.vs += (-(s.scale - 1) * K - s.vs * C) * dt;
        s.x += s.vx * dt;
        s.y += s.vy * dt;
        s.scale += s.vs * dt;
        if (Math.hypot(s.x, s.y) < 0.8 && Math.abs(s.scale - 1) < 0.004 && Math.hypot(s.vx, s.vy) < 8) {
          Object.assign(s, { phase: "home", x: 0, y: 0, vx: 0, vy: 0, scale: 1, vs: 0 });
          introDone.current?.();
        }
      } else if (s.phase === "drag") {
        const px = s.x;
        const py = s.y;
        const k = 1 - 0.0006 ** dt; // líné následování prstu = odpor vody
        s.x += (s.tx - s.x) * k;
        s.y += (s.ty - s.y) * k;
        s.vx = (s.x - px) / Math.max(dt, 0.001);
        s.vy = (s.y - py) / Math.max(dt, 0.001);
      } else if (s.phase === "free") {
        const drag = 0.07 ** dt;
        s.vx *= drag;
        s.vy *= drag;
        s.x += s.vx * dt;
        s.y += s.vy * dt;
        const b = bounds();
        // náraz do okraje: kapka se v ose nárazu splácne a do strany rozteče (kopnutí do pružiny deformace)
        const splat = (axis: "x" | "y", impact: number) => {
          const k = Math.min(9, impact / 160);
          if (axis === "x") { s.strainV.xx -= k; s.strainV.yy += k * 0.6; }
          else { s.strainV.yy -= k; s.strainV.xx += k * 0.6; }
        };
        // a o stěnu šplouchne: bod dotyku je na okraji kapky, normála míří zpátky do obrazovky
        const cx = () => s.homeX + s.x;
        const cy = () => s.homeY + s.y;
        const EDGE = HALF - 1;
        if (s.x < b.minX) { splat("x", Math.abs(s.vx)); s.x = b.minX; splash(cx() - EDGE, cy(), 1, 0, Math.abs(s.vx), s.vy); s.vx = Math.abs(s.vx) * 0.55; }
        if (s.x > b.maxX) { splat("x", Math.abs(s.vx)); s.x = b.maxX; splash(cx() + EDGE, cy(), -1, 0, Math.abs(s.vx), -s.vy); s.vx = -Math.abs(s.vx) * 0.55; }
        if (s.y < b.minY) { splat("y", Math.abs(s.vy)); s.y = b.minY; splash(cx(), cy() - EDGE, 0, 1, Math.abs(s.vy), -s.vx); s.vy = Math.abs(s.vy) * 0.55; }
        if (s.y > b.maxY) { splat("y", Math.abs(s.vy)); s.y = b.maxY; splash(cx(), cy() + EDGE, 0, -1, Math.abs(s.vy), s.vx); s.vy = -Math.abs(s.vy) * 0.55; }
        s.freeFor += dt;
        s.slowFor = Math.hypot(s.vx, s.vy) < 70 ? s.slowFor + dt : 0;
        if (s.slowFor > 0.45 || s.freeFor > 2.4) s.phase = "return";
      } else {
        // návrat (měkká pružina + vlnění kolmo ke směru) nebo dock (pružná, málo tlumená → při scrollu poskočí)
        const returning = s.phase === "return";
        const K = returning ? 20 : 150;
        const C = returning ? 7 : 7.5;
        let ax = -s.x * K - s.vx * C;
        let ay = -s.y * K - s.vy * C;
        if (returning) {
          const dist = Math.hypot(s.x, s.y);
          const sway = Math.sin(s.clock * 7.5) * Math.min(1, dist / 160) * 520;
          ax += (-s.y / (dist || 1)) * sway;
          ay += (s.x / (dist || 1)) * sway;
          if (dist < 1.5 && Math.hypot(s.vx, s.vy) < 10) s.phase = "home";
        }
        s.vx += ax * dt;
        s.vy += ay * dt;
        s.x += s.vx * dt;
        s.y += s.vy * dt;
        // v docku měkký doraz: dolů jen kousek (jinak by vyjel z obrazovky), nahoru víc
        if (!returning) {
          if (s.y > 16) { s.y = 16 + (s.y - 16) * 0.35; s.vy *= 0.6; }
          if (s.y < -46) { s.y = -46 + (s.y + 46) * 0.35; s.vy *= 0.6; }
        }
      }

      const speed = Math.hypot(s.vx, s.vy);
      const atHome = s.phase === "home";
      // pohupování v docku nabíhá postupně, ať po doplutí nic necukne
      s.homeT = atHome ? s.homeT + dt : 0;
      const ramp = Math.min(1, s.homeT / 1.2);
      const ease = ramp * ramp * (3 - 2 * ramp);
      const bob = atHome ? Math.sin(s.clock * 1.7) * 3 * ease : 0;
      const tilt = atHome ? Math.sin(s.clock * 1.15) * 2.5 * ease : Math.max(-14, Math.min(14, s.vx / 90));
      const scale = s.scale !== 1 ? ` scale(${s.scale.toFixed(4)})` : "";
      if (button.current) button.current.style.transform = `translate3d(${s.x.toFixed(2)}px, ${(s.y + bob).toFixed(2)}px, 0) rotate(${tilt.toFixed(2)}deg)${scale}`;

      // Želé / kapka vody: deformace je vlastní podtlumená pružina (tenzor natažení exx, eyy, exy).
      // Cíl = natažení ve směru pohybu a zúžení napříč. Po zastavení cíl spadne na nulu, pružina
      // přestřelí → kapka se splácne, pak zase natáhne a pár kmity dozní.
      const amount = s.phase === "fly" ? Math.min(0.1, speed / 7000) : Math.min(0.36, speed / 2300);
      const nx = speed > 1 ? s.vx / speed : 0;
      const ny = speed > 1 ? s.vy / speed : 0;
      const target = {
        xx: amount * (1.5 * nx * nx - 0.5),
        yy: amount * (1.5 * ny * ny - 0.5),
        xy: amount * 1.5 * nx * ny,
      };
      const KS = 330;
      const CS = 10;
      for (const key of ["xx", "yy", "xy"] as const) {
        s.strainV[key] += (KS * (target[key] - s.strain[key]) - CS * s.strainV[key]) * dt;
        s.strain[key] = Math.max(-0.38, Math.min(0.38, s.strain[key] + s.strainV[key] * dt));
      }
      const e = s.strain;
      const wobble = Math.abs(e.xx) + Math.abs(e.yy) + Math.abs(e.xy);
      if (floater.current) {
        floater.current.style.transform = wobble > 0.002
          ? `matrix(${(1 + e.xx).toFixed(4)}, ${e.xy.toFixed(4)}, ${e.xy.toFixed(4)}, ${(1 + e.yy).toFixed(4)}, 0, 0)`
          : "";
      }
      const root = mascot.current?.root;
      // obrys se při pohybu a doznívání víc vlní (čte blob.ts)
      if (root) root.dataset.excite = Math.min(1, speed / 1400 + wobble * 2.2).toFixed(2);
      if (root && !root.dataset.scrollLook) {
        if (speed > 140) root.dataset.look = `${(s.vx / speed).toFixed(2)},${(s.vy / speed).toFixed(2)}`;
        else delete root.dataset.look;
      }
      frame = requestAnimationFrame(step);
    };
    frame = requestAnimationFrame(step);
    return () => cancelAnimationFrame(frame);
  }, [reduce]);

  // scroll: maskot se v docku opozdí a pružně dorovná, oči koukají směrem scrollu
  useEffect(() => {
    if (reduce) return;
    let previous = window.scrollY;
    let settle = 0;
    const onScroll = () => {
      const delta = window.scrollY - previous;
      previous = window.scrollY;
      const s = sim.current;
      if (s.phase === "home") {
        // zhoupnutí proti směru scrollu + lehké vybočení do strany, jako kapka na hladině
        s.vy = Math.max(-460, Math.min(460, s.vy - Math.max(-320, Math.min(320, delta * 20))));
        s.vx = Math.max(-200, Math.min(200, s.vx + Math.sin(s.clock * 3.1) * Math.min(70, Math.abs(delta) * 2.5)));
      }
      const root = mascot.current?.root;
      if (root) {
        root.dataset.scrollLook = "1";
        root.dataset.look = `0,${delta > 0 ? 1 : -1}`;
      }
      window.clearTimeout(settle);
      settle = window.setTimeout(() => {
        if (root) { delete root.dataset.scrollLook; delete root.dataset.look; }
      }, 180);
    };
    window.addEventListener("scroll", onScroll, { passive: true });
    return () => { window.removeEventListener("scroll", onScroll); window.clearTimeout(settle); };
  }, [reduce]);

  // při otevření sheetu se maskot vrátí domů, ať sheet vyroste z docku
  useEffect(() => {
    const root = mascot.current?.root;
    if (!hidden) {
      paused.current = false;
      if (root) delete root.dataset.paused;
      return;
    }
    // domů a narovnat (homeT = 0 → houpání i náklon začnou od nuly), ať se okno vrací do klidného maskota
    Object.assign(sim.current, { phase: "home", x: 0, y: 0, vx: 0, vy: 0, homeT: 0 });
    setHeld(false);
    // po doznění schovávací animace maskot i jeho fyziku zastavit, ať nezdržují animaci okna
    const timer = window.setTimeout(() => {
      paused.current = true;
      if (root) root.dataset.paused = "1";
    }, 220);
    return () => window.clearTimeout(timer);
  }, [hidden]);

  // „Snědl jsem to“ – po uložení jídla
  useEffect(() => {
    if (fedPulse) pendingFeed.current = true;
  }, [fedPulse]);
  // „nafouknutí“ až ve chvíli, kdy je maskot zase vidět (okno do něj právě doteklo)
  useEffect(() => {
    if (hidden || !pendingFeed.current) return;
    pendingFeed.current = false;
    const timer = window.setTimeout(() => squash(mascot.current?.body ?? null, "feed"), 140);
    return () => window.clearTimeout(timer);
  }, [hidden, fedPulse]);

  // jednorázový radostný poskok při splněných bílkovinách
  useEffect(() => {
    const previous = lastMood.current;
    lastMood.current = mood;
    if (mood === "success" && previous !== "success") {
      const timer = window.setTimeout(() => squash(mascot.current?.body ?? null, "hop"), 900);
      return () => window.clearTimeout(timer);
    }
  }, [mood]);

  const open = () => {
    Object.assign(sim.current, { phase: "home", x: 0, y: 0, vx: 0, vy: 0 });
    squash(mascot.current?.body ?? null, "poke");
    onOpen();
  };

  const onPointerDown = (event: PointerEvent<HTMLButtonElement>) => {
    const s = sim.current;
    if (hidden || event.button !== 0 || s.phase === "intro" || s.phase === "fly") return;
    const home = anchor.current?.getBoundingClientRect();
    if (home) { s.homeX = home.left + home.width / 2; s.homeY = home.top + home.height / 2; }
    s.pointerId = event.pointerId;
    s.startX = event.clientX;
    s.startY = event.clientY;
    s.grabX = event.clientX - (s.homeX + s.x);
    s.grabY = event.clientY - (s.homeY + s.y);
    s.moved = false;
    s.suppressClick = false;
    event.currentTarget.setPointerCapture(event.pointerId);
  };

  const onPointerMove = (event: PointerEvent<HTMLButtonElement>) => {
    const s = sim.current;
    if (event.pointerId !== s.pointerId || reduce) return;
    if (!s.moved && Math.hypot(event.clientX - s.startX, event.clientY - s.startY) < TAP_SLOP) return;
    if (!s.moved) {
      s.moved = true;
      s.phase = "drag";
      setHeld(true);
    }
    const b = bounds();
    s.tx = Math.max(b.minX - 30, Math.min(b.maxX + 30, event.clientX - s.grabX - s.homeX));
    s.ty = Math.max(b.minY - 30, Math.min(b.maxY + 30, event.clientY - s.grabY - s.homeY));
  };

  const release = (event: PointerEvent<HTMLButtonElement>, cancelled: boolean) => {
    const s = sim.current;
    if (event.pointerId !== s.pointerId) return;
    s.pointerId = -1;
    if (event.currentTarget.hasPointerCapture(event.pointerId)) event.currentTarget.releasePointerCapture(event.pointerId);
    if (s.moved) {
      s.phase = "free";
      s.vx *= 1.15;
      s.vy *= 1.15;
      s.freeFor = 0;
      s.slowFor = 0;
      s.suppressClick = true;
      setHeld(false);
      squash(mascot.current?.body ?? null, "poke");
    } else if (cancelled) {
      s.suppressClick = true;
    }
  };

  // Otevírá se až na click (ne na pointerup): kdyby se dock schoval už při zvednutí prstu,
  // iOS by následný click doručil prvku pod maskotem (třeba řádku jídla) a otevřela by se dvě okna.
  const onClick = (event: MouseEvent<HTMLButtonElement>) => {
    event.preventDefault();
    event.stopPropagation();
    const s = sim.current;
    if (s.suppressClick) { s.suppressClick = false; return; }
    if (!hidden && s.phase !== "intro" && s.phase !== "fly") open();
  };

  return (
    <div className="dock-layer">
      <div className="dock-scrim" />
      {!reduce && <canvas ref={attachSplash} className="splash-layer" aria-hidden="true" />}
      <div ref={anchor} className={hidden ? (morph ? "dock-anchor is-morph" : "dock-anchor is-hidden") : "dock-anchor"}>
        <button
          ref={button}
          type="button"
          className="dock-button"
          aria-label="Zapsat jídlo"
          tabIndex={hidden ? -1 : 0}
          onPointerDown={onPointerDown}
          onPointerMove={onPointerMove}
          onPointerUp={(event) => release(event, false)}
          onPointerCancel={(event) => release(event, true)}
          onClick={onClick}
        >
          <div ref={floater} className="dock-float">
            <Mascot ref={mascot} mood={held ? "success" : mood} size={78} eyeTarget={held ? undefined : eyeTarget} />
          </div>
        </button>
      </div>
    </div>
  );
}

/**
 * Pozadí úvodu (pod maskotem z docku): drží plochu a nápis, dokud maskot sedí uprostřed,
 * pak se rozplyne, zatímco maskot sám dopluje do docku. Maskot tu záměrně není – je to pořád ten jeden z docku.
 */
export function MascotIntro() {
  return (
    <motion.div
      className="intro-layer"
      initial={{ opacity: 1 }}
      animate={{ opacity: 0 }}
      exit={{ opacity: 0 }}
      transition={{ duration: 0.45, delay: INTRO_HOLD + 0.08, ease: [0.22, 1, 0.36, 1] }}
    >
      <motion.p
        className="intro-brand"
        initial={{ opacity: 0, y: 6 }}
        animate={{ opacity: [0, 1, 1, 0], y: [6, 0, 0, 8] }}
        transition={{ duration: INTRO_HOLD + 0.3, times: [0, 0.3, 0.7, 1] }}
      >
        Eternity
      </motion.p>
    </motion.div>
  );
}
