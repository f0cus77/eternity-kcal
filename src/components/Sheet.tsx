import { useEffect, useLayoutEffect, useRef, useState, type ReactNode } from "react";
import { createPortal } from "react-dom";
import { motion, useDragControls, useReducedMotion, type PanInfo } from "framer-motion";
import { X } from "lucide-react";

import { morphClose, morphOpen, morphReset, morphShadow, type MorphParts } from "@/lib/morph";
import { EASE_IN, spring } from "@/lib/motion";

interface SheetProps {
  open: boolean;
  onClose: () => void;
  title: ReactNode;
  label: string;
  children: ReactNode;
  /** "mascot" = sheet vyroste z maskota v docku; "slide" = klasický výjezd zespodu */
  origin?: "mascot" | "slide";
  tall?: boolean;
  onExitComplete?: () => void;
  headerAction?: ReactNode;
}

// lehce podtlumená pružina: okno dojede s nepatrným dosednutím jako v iOS
const OPEN_SPRING = { stiffness: 430, damping: 37, mass: 1 };

let openSheets = 0;
const lockScroll = () => {
  openSheets += 1;
  if (openSheets === 1) document.documentElement.classList.add("is-locked");
};
const unlockScroll = () => {
  openSheets = Math.max(0, openSheets - 1);
  if (openSheets === 0) document.documentElement.classList.remove("is-locked");
};

/** Zamkne scroll stránky pod překryvem (sdílené počítadlo pro vnořené sheety). */
export function useScrollLock(active: boolean) {
  useEffect(() => {
    if (!active) return;
    lockScroll();
    return unlockScroll;
  }, [active]);
}

/**
 * Tělo plovoucího okna: výška podle obsahu, změna obsahu (záložka, načítání, výsledek) se dorovná plynule.
 * Když obsah přeroste dostupnou výšku, tělo se v rámci okna scrolluje.
 */
function AutoHeightBody({ children }: { children: ReactNode }) {
  const inner = useRef<HTMLDivElement>(null);
  const [height, setHeight] = useState<number | null>(null);
  const [animate, setAnimate] = useState(false);

  useLayoutEffect(() => {
    const el = inner.current;
    if (!el) return;
    setHeight(el.offsetHeight);
    const frame = requestAnimationFrame(() => setAnimate(true));
    const observer = new ResizeObserver(() => setHeight(el.offsetHeight));
    observer.observe(el);
    return () => { cancelAnimationFrame(frame); observer.disconnect(); };
  }, []);

  return (
    <div className={animate ? "sheet-body is-animated" : "sheet-body"} style={height === null ? undefined : { height }}>
      <div ref={inner} className="sheet-body__inner">{children}</div>
    </div>
  );
}

/** Plovoucí skleněné okno (iOS glass). Animuje transform a opacity, zavírá se i tažením dolů. */
export default function Sheet({ open, onClose, title, label, children, origin = "slide", tall = false, onExitComplete, headerAction }: SheetProps) {
  const reduce = useReducedMotion();
  const controls = useDragControls();

  useEffect(() => {
    if (!open) return;
    lockScroll();
    const onKey = (event: KeyboardEvent) => { if (event.key === "Escape") onClose(); };
    window.addEventListener("keydown", onKey);
    return () => {
      unlockScroll();
      window.removeEventListener("keydown", onKey);
    };
  }, [open, onClose]);

  // iOS: když vyjede klávesnice a posune se viewport, kurzor v poli uvnitř fixního okna zůstane
  // viset na staré pozici. Po každé změně viewportu ho v aktivním poli přimějeme překreslit.
  useEffect(() => {
    const viewport = window.visualViewport;
    if (!open || !viewport) return;
    let frameId = 0;
    const repaintCaret = () => {
      cancelAnimationFrame(frameId);
      frameId = requestAnimationFrame(() => {
        const field = document.activeElement;
        if (!(field instanceof HTMLInputElement || field instanceof HTMLTextAreaElement) || !sheetEl.current?.contains(field)) return;
        try {
          const { selectionStart, selectionEnd } = field;
          if (selectionStart !== null && selectionEnd !== null) field.setSelectionRange(selectionStart, selectionEnd);
        } catch { /* number input výběr nepodporuje */ }
        field.style.transform = "translateZ(0)";
        requestAnimationFrame(() => { field.style.transform = ""; });
      });
    };
    viewport.addEventListener("resize", repaintCaret);
    viewport.addEventListener("scroll", repaintCaret);
    return () => {
      cancelAnimationFrame(frameId);
      viewport.removeEventListener("resize", repaintCaret);
      viewport.removeEventListener("scroll", repaintCaret);
    };
  }, [open]);

  const onDragEnd = (_: unknown, info: PanInfo) => {
    if (info.offset.y > 110 || info.velocity.y > 650) onClose();
  };

  // Připojení řídí sheet sám (ne AnimatePresence): po zavírací animaci se odpojí vždy,
  // i kdyby se nějaká animace zasekla. Během zavírání už nechytá kliky.
  const [mounted, setMounted] = useState(open);
  const exitDone = useRef(onExitComplete);
  exitDone.current = onExitComplete;
  const frame = useRef<HTMLDivElement>(null);
  const scrim = useRef<HTMLDivElement>(null);

  useEffect(() => { if (open) setMounted(true); }, [open]);

  const sheetEl = useRef<HTMLElement>(null);
  const skinEl = useRef<HTMLElement>(null);
  const morphClone = useRef<HTMLSpanElement>(null);
  const shadowEl = useRef<HTMLSpanElement>(null);

  // Okno z maskota: skutečné okno se odkrývá ořezem z obrysu maskota (viz lib/morph.ts)
  useLayoutEffect(() => {
    if (!mounted || origin !== "mascot" || reduce) return;
    const sheet = sheetEl.current;
    const f = frame.current;
    const s = scrim.current;
    const skin = skinEl.current;
    const clone = morphClone.current;
    const shadow = shadowEl.current;
    const mascotBody = document.querySelector<HTMLElement>(".dock-button .b-body");
    const mascotRoot = document.querySelector(".dock-button .blob");
    if (!sheet || !f || !s || !skin || !clone || !shadow || !mascotBody) return;
    const content = [...sheet.querySelectorAll<HTMLElement>(":scope > .sheet-head, :scope > .sheet-body")];
    const parts: MorphParts = { sheet, frame: f, content, skin, clone, shadow };
    const settle = () => {
      morphReset(parts);
      skin.style.display = "none";
    };
    settle();
    s.getAnimations().forEach((animation) => animation.cancel());
    // střed z ohraničení, velikost z rozvržení: natočený maskot má ohraničení větší než sám sebe
    const bounds = mascotBody.getBoundingClientRect();
    const cx = bounds.left + bounds.width / 2;
    const cy = bounds.top + bounds.height / 2;
    const from = new DOMRect(cx - mascotBody.offsetWidth / 2, cy - mascotBody.offsetHeight / 2, mascotBody.offsetWidth, mascotBody.offsetHeight);
    const to = sheet.getBoundingClientRect();
    skin.style.display = "block";
    morphShadow(parts);

    if (open) {
      sheet.style.visibility = "";
      s.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 180, easing: "ease-out", fill: "both" });
      const shape = morphOpen(parts, mascotRoot, from, to);
      shape.finished.then(() => {
        settle();
        sheet.focus({ preventScroll: true });
      }, () => { /* přerušeno zavřením */ });
      return;
    }

    s.animate([{ opacity: 1 }, { opacity: 0 }], { duration: 200, easing: "ease-in", fill: "both" });
    const shape = morphClose(parts, mascotRoot, from, to);
    let done = false;
    // Předávka maskotovi v docku v jediném snímku: dock se ukáže a ve stejném vykreslení (layout effect
    // v MascotDock pošle událost) zmizí okno i kopie. Dva maskoti naráz by zdvojili poloprůhlednou záři.
    const onDockShown = () => {
      sheet.style.visibility = "hidden";
      settle();
    };
    window.addEventListener("eternity:dock-shown", onDockShown);
    const finish = () => {
      if (done) return;
      done = true;
      exitDone.current?.();
      document.querySelector<HTMLElement>(".dock-button")?.focus({ preventScroll: true });
      requestAnimationFrame(() => requestAnimationFrame(() => setMounted(false)));
    };
    shape.finished.then(finish, () => { /* zrušeno novým otevřením */ });
    const fallback = window.setTimeout(finish, 800);
    return () => { done = true; window.clearTimeout(fallback); window.removeEventListener("eternity:dock-shown", onDockShown); };
  }, [open, mounted, origin, reduce]);

  // Ostatní okna (a záloha bez maskota): výjezd zespodu přes Web Animations API.
  // Okno samotné průhlednost neanimuje (průhledný rodič by rozbil rozmazání skla pod oknem).
  useLayoutEffect(() => {
    if (!mounted) return;
    const f = frame.current;
    const s = scrim.current;
    if (!f || !s) return;
    if (origin === "mascot" && !reduce && document.querySelector(".dock-button .b-body")) return;
    const fromMascot = origin === "mascot";
    const hidden: Keyframe = reduce
      ? { opacity: 0 }
      : fromMascot ? { transform: "translateY(24px) scale(.16)", opacity: 0 } : { transform: "translateY(115%)" };
    const shown: Keyframe = reduce ? { opacity: 1 } : { transform: "none", opacity: 1 };
    f.getAnimations().forEach((animation) => animation.cancel());
    s.getAnimations().forEach((animation) => animation.cancel());

    if (open) {
      const timing = reduce ? { duration: 160, easing: "ease-out" } : spring(OPEN_SPRING);
      const frames = fromMascot && !reduce ? [hidden, { opacity: 1, offset: 0.12 }, shown] : [hidden, shown];
      const opening = f.animate(frames, { ...timing, fill: "both" });
      // po dojetí animaci zrušit: okno pak stojí bez aktivní animace (výchozí styl = konečný stav)
      opening.finished.then(() => opening.cancel(), () => { /* přerušeno zavřením */ });
      s.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 240, easing: "ease-out", fill: "both" });
      return;
    }

    const frames = fromMascot && !reduce ? [shown, { opacity: 1, offset: 0.75 }, hidden] : [shown, hidden];
    const closing = f.animate(frames, { duration: reduce ? 160 : 230, easing: EASE_IN, fill: "both" });
    s.animate([{ opacity: 1 }, { opacity: 0 }], { duration: 200, easing: "ease-in", fill: "both" });
    let done = false;
    const finish = () => {
      if (done) return;
      done = true;
      setMounted(false);
      exitDone.current?.();
    };
    closing.finished.then(finish, () => { /* zrušeno novým otevřením */ });
    const fallback = window.setTimeout(finish, 450);
    return () => { done = true; window.clearTimeout(fallback); };
  }, [open, mounted, origin, reduce]);

  if (!mounted) return null;

  return createPortal(
    <div className="sheet-root" style={{ pointerEvents: open ? "auto" : "none" }} aria-hidden={!open || undefined}>
        <div ref={scrim} className="sheet-scrim" onClick={onClose} style={{ opacity: 0 }} />
        <div ref={frame} className="sheet-frame">
          {origin === "mascot" && <span ref={shadowEl} className="sheet-shadow" aria-hidden="true" style={{ display: "none" }} />}
          <motion.section
            ref={sheetEl}
            role="dialog"
            aria-modal="true"
            aria-label={label}
            className={`sheet${tall ? " sheet--composer" : ""}`}
            tabIndex={-1}
            drag={reduce ? false : "y"}
            dragControls={controls}
            dragListener={false}
            dragConstraints={{ top: 0, bottom: 0 }}
            dragElastic={{ top: 0, bottom: 0.7 }}
            onDragEnd={onDragEnd}
          >
            <header className="sheet-head" onPointerDown={(event) => controls.start(event)}>
              <span className="sheet-grabber" aria-hidden="true" />
              <h2>{title}</h2>
              <div className="sheet-head__actions">
                {headerAction}
                <button type="button" className="icon-button" onClick={onClose} aria-label="Zavřít"><X size={18} /></button>
              </div>
            </header>
            <AutoHeightBody>{children}</AutoHeightBody>
            {origin === "mascot" && <i ref={skinEl} className="sheet-skin" aria-hidden="true" style={{ display: "none" }} />}
          </motion.section>
        </div>
        {origin === "mascot" && <span ref={morphClone} className="morph-clone" aria-hidden="true" style={{ display: "none" }} />}
    </div>,
    document.body,
  );
}
