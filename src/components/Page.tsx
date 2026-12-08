import { useLayoutEffect, useRef, type ReactNode } from "react";
import { useReducedMotion } from "framer-motion";

import { useScrollLock } from "@/components/Sheet";
import { EASE_IN, spring } from "@/lib/motion";

interface PageProps {
  open: boolean;
  label: string;
  /** zavírací animace doběhla (nebo ji ukončila pojistka) – rodič stránku odpojí */
  onExited: () => void;
  children: ReactNode;
}

const ENTER_SPRING = { stiffness: 380, damping: 38 };

/**
 * Celoobrazovková stránka (Historie, Moje jídla). Připojení řídí rodič přes onExited, ne AnimatePresence:
 * ta čekala na doznění všech vnořených animací (třeba sdílené layoutId pilulky) a zavřená, ale průhledná
 * stránka pak zůstala ležet přes celou appku a brala kliky i scroll. Tady stránka při zavírání hned
 * přestane chytat dotyky, odemkne scroll a po animaci (nebo nejpozději pojistkou) se ohlásí.
 */
export default function Page({ open, label, onExited, children }: PageProps) {
  const reduce = useReducedMotion();
  const el = useRef<HTMLElement>(null);
  const exited = useRef(onExited);
  exited.current = onExited;
  useScrollLock(open);

  useLayoutEffect(() => {
    const node = el.current;
    if (!node) return;
    node.getAnimations().forEach((animation) => animation.cancel());
    if (open) {
      const timing = reduce ? { duration: 160, easing: "ease-out" } : spring(ENTER_SPRING);
      const entering = node.animate(
        reduce ? [{ opacity: 0 }, { opacity: 1 }] : [{ opacity: 0, transform: "translateY(28px)" }, { opacity: 1, transform: "none" }],
        { ...timing, fill: "both" },
      );
      entering.finished.then(() => entering.cancel(), () => { /* přerušeno zavřením */ });
      return;
    }
    const leaving = node.animate(
      reduce ? [{ opacity: 1 }, { opacity: 0 }] : [{ opacity: 1, transform: "none" }, { opacity: 0, transform: "translateY(20px)" }],
      { duration: reduce ? 140 : 180, easing: EASE_IN, fill: "both" },
    );
    let done = false;
    const finish = () => {
      if (done) return;
      done = true;
      exited.current();
    };
    leaving.finished.then(finish, () => { /* zrušeno novým otevřením */ });
    const fallback = window.setTimeout(finish, 400);
    return () => { done = true; window.clearTimeout(fallback); };
  }, [open, reduce]);

  return (
    <section
      ref={el}
      className="page"
      role="dialog"
      aria-modal="true"
      aria-label={label}
      aria-hidden={!open || undefined}
      style={open ? undefined : { pointerEvents: "none" }}
    >
      {children}
    </section>
  );
}
