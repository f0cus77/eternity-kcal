import { useState, type MouseEvent } from "react";
import { flushSync } from "react-dom";
import { useReducedMotion } from "framer-motion";

import type { Theme } from "@/hooks/useTheme";

type ViewTransitionDocument = Document & { startViewTransition?: (update: () => void) => { ready: Promise<void> } };

// Palma: listy vycházejí až z boků kruhu – na každé straně trs tří listů (šikmo nahoru, do strany, šikmo dolů)
// z bodu těsně uvnitř okraje (27.4, 16.3 vpravo, zrcadlově vlevo), na koncích převisají. Leží ZA kruhem, takže
// vystupují zpoza jeho boku. List = srpek s pilovitou spodní hranou (scratchpad frond-proto9 varianta H).
// dir = strana (+1 vpravo, −1 vlevo): směr švihu i bod otáčení.
const FRONDS = [
  { dir: 1, d: "M27.4 16.3L27.4 15.9L27.5 15.5L27.6 15.1L27.8 14.8L28 14.4L28.1 14.1L28.3 13.7L28.5 13.4L28.8 13.1L29 12.8L29.3 12.6L29.5 12.3L29.8 12.1L30.1 11.8L30.4 11.6L30.7 11.4L31 11.2L31.3 11.1L31.6 10.9L31.9 10.8L32.3 10.7L32.6 10.6L32.9 10.6L33.3 10.5L33.6 10.5L34 10.5L34.3 10.5L34.7 10.6L35 10.7L35.4 10.8L35.7 10.9L36 11L36.3 11.2L36.6 11.4L37 11.6L37.2 11.8L37.5 12L37.8 12.3L38 12.6L38.2 13L38.2 13L37.7 13L37.3 12.9L37 12.8L36.8 12.6L36.5 12.4L36.2 12.2L36 12.1L35.7 12L35.2 12.9L35 12.7L34.7 12.5L34.5 12.3L34.3 12.2L34 12.1L33.7 12L33.5 11.9L33.4 13.3L33.2 13.1L32.9 12.9L32.6 12.8L32.3 12.7L32 12.6L31.7 12.6L31.4 12.7L31.1 12.7L31.5 13.8L31.1 13.8L30.7 13.8L30.4 13.8L30 13.9L29.7 14L29.4 14.1L29.1 14.3L28.8 14.6L28.6 14.8L28.4 15.1L28.1 15.4L27.9 15.7L27.7 16L27.4 16.3Z" },
  { dir: 1, d: "M27.4 16.3L27.6 16L27.9 15.8L28.2 15.6L28.5 15.4L28.8 15.3L29.1 15.2L29.5 15L29.8 14.9L30.2 14.9L30.5 14.8L30.8 14.7L31.2 14.7L31.6 14.7L31.9 14.7L32.3 14.7L32.6 14.7L33 14.7L33.3 14.8L33.7 14.9L34 15L34.4 15.1L34.7 15.2L35 15.4L35.4 15.6L35.7 15.7L36 15.9L36.3 16.2L36.6 16.4L36.8 16.7L37.1 17L37.3 17.2L37.5 17.6L37.8 17.9L38 18.2L38.1 18.6L38.3 18.9L38.4 19.3L38.5 19.7L38.6 20.1L38.6 20.6L38.6 20.6L38.1 20.4L37.8 20.1L37.6 19.8L37.4 19.5L37.3 19.2L37.1 18.9L36.9 18.6L36.7 18.3L35.7 18.8L35.6 18.5L35.5 18.2L35.4 17.9L35.2 17.6L35.1 17.4L34.9 17.1L34.7 16.9L33.8 18.1L33.7 17.8L33.5 17.5L33.3 17.2L33.1 16.9L32.9 16.6L32.7 16.4L32.4 16.2L32.1 16.1L31.7 17.3L31.5 17L31.2 16.8L30.9 16.5L30.6 16.3L30.3 16.2L30 16.1L29.7 16.1L29.3 16.1L29 16.1L28.7 16.2L28.4 16.2L28.1 16.2L27.7 16.3L27.4 16.3Z" },
  { dir: 1, d: "M27.4 16.3L27.7 16.3L28.1 16.3L28.4 16.4L28.7 16.5L29 16.6L29.3 16.7L29.6 16.9L29.9 17L30.2 17.2L30.4 17.3L30.7 17.5L31 17.7L31.3 17.9L31.6 18.1L31.8 18.3L32.1 18.6L32.3 18.8L32.6 19.1L32.8 19.3L33 19.6L33.2 19.9L33.4 20.2L33.6 20.5L33.8 20.8L34 21.1L34.1 21.5L34.3 21.8L34.4 22.2L34.5 22.5L34.6 22.9L34.7 23.3L34.8 23.7L34.8 24.1L34.9 24.5L34.9 24.9L34.9 25.3L34.9 25.7L34.8 26.1L34.8 26.6L34.6 27L34.6 27L34.2 26.6L34.1 26.2L34 25.8L34 25.4L33.9 25L33.9 24.7L33.9 24.3L33.8 23.9L32.7 23.9L32.8 23.5L32.8 23.2L32.8 22.8L32.8 22.5L32.8 22.2L32.7 21.8L32.6 21.5L31.3 22L31.4 21.6L31.4 21.2L31.4 20.9L31.3 20.5L31.3 20.2L31.2 19.9L31.1 19.6L30.9 19.3L29.9 19.9L29.9 19.5L29.8 19.2L29.7 18.8L29.6 18.5L29.4 18.2L29.3 17.9L29.1 17.7L28.8 17.5L28.6 17.3L28.3 17.1L28.1 16.9L27.9 16.7L27.6 16.5L27.4 16.3Z" },
  { dir: -1, d: "M8.6 16.3L8.5 15.8L8.4 15.4L8.3 15L8.1 14.7L7.9 14.3L7.7 13.9L7.4 13.6L7.2 13.3L7 13L6.7 12.7L6.4 12.4L6.1 12.2L5.9 11.9L5.6 11.7L5.2 11.5L4.9 11.3L4.6 11.2L4.3 11.1L3.9 10.9L3.6 10.8L3.2 10.8L2.9 10.7L2.6 10.7L2.2 10.7L1.9 10.7L1.5 10.8L1.2 10.8L0.8 10.9L0.5 11L0.2 11.2L-0.2 11.3L-0.5 11.5L-0.8 11.7L-1 11.9L-1.3 12.2L-1.6 12.5L-1.8 12.7L-2.1 13.1L-2.3 13.4L-2.4 13.8L-2.4 13.8L-1.9 13.7L-1.6 13.6L-1.3 13.4L-1 13.2L-0.8 12.9L-0.5 12.7L-0.3 12.6L0 12.4L0.6 13.2L0.8 13L1 12.8L1.2 12.6L1.4 12.4L1.7 12.2L1.9 12.1L2.2 12L2.4 13.4L2.6 13.1L2.8 13L3.1 12.8L3.4 12.7L3.7 12.6L4 12.6L4.3 12.6L4.6 12.7L4.3 13.8L4.7 13.7L5.1 13.7L5.4 13.7L5.8 13.7L6.1 13.9L6.4 14L6.8 14.2L7 14.5L7.3 14.7L7.5 15L7.8 15.3L8 15.7L8.3 16L8.6 16.3Z" },
  { dir: -1, d: "M8.6 16.3L8.3 16L8 15.9L7.7 15.7L7.4 15.6L7 15.5L6.7 15.4L6.4 15.4L6 15.3L5.7 15.3L5.3 15.2L4.9 15.2L4.6 15.2L4.2 15.3L3.9 15.3L3.5 15.3L3.2 15.4L2.8 15.5L2.5 15.6L2.1 15.7L1.8 15.9L1.4 16L1.1 16.2L0.8 16.4L0.5 16.6L0.2 16.8L-0.1 17L-0.4 17.3L-0.6 17.5L-0.9 17.8L-1.1 18.1L-1.4 18.4L-1.6 18.7L-1.7 19.1L-1.9 19.4L-2.1 19.8L-2.2 20.2L-2.3 20.5L-2.4 20.9L-2.4 21.4L-2.4 21.8L-2.4 21.8L-1.9 21.5L-1.7 21.2L-1.5 20.9L-1.3 20.6L-1.2 20.3L-1 20L-0.9 19.7L-0.7 19.4L0.3 19.8L0.4 19.5L0.5 19.2L0.6 18.9L0.7 18.6L0.9 18.3L1.1 18.1L1.3 17.8L2.3 18.9L2.4 18.6L2.5 18.2L2.6 17.9L2.8 17.6L3 17.3L3.3 17.1L3.5 16.9L3.8 16.7L4.3 17.9L4.6 17.5L4.8 17.2L5.1 17L5.4 16.8L5.7 16.6L6 16.5L6.3 16.4L6.6 16.3L7 16.3L7.3 16.3L7.6 16.3L7.9 16.3L8.3 16.3L8.6 16.3Z" },
  { dir: -1, d: "M8.6 16.3L8.3 16.3L8 16.5L7.7 16.6L7.4 16.7L7.1 16.9L6.9 17.1L6.6 17.2L6.3 17.4L6.1 17.6L5.8 17.8L5.5 18L5.3 18.3L5.1 18.5L4.8 18.7L4.6 19L4.4 19.3L4.1 19.5L3.9 19.8L3.7 20.1L3.5 20.4L3.4 20.7L3.2 21L3 21.3L2.9 21.7L2.7 22L2.6 22.3L2.5 22.7L2.4 23.1L2.3 23.4L2.2 23.8L2.1 24.2L2.1 24.6L2.1 24.9L2 25.3L2 25.7L2.1 26.1L2.1 26.6L2.1 27L2.2 27.4L2.4 27.8L2.4 27.8L2.7 27.4L2.8 27L2.9 26.6L2.9 26.2L2.9 25.8L3 25.5L3 25.1L3 24.8L4 24.6L4 24.3L4 23.9L4 23.6L3.9 23.2L4 22.9L4 22.6L4.1 22.2L5.3 22.5L5.3 22.2L5.2 21.8L5.2 21.4L5.2 21.1L5.3 20.7L5.3 20.4L5.4 20.1L5.6 19.8L6.6 20.2L6.6 19.9L6.6 19.5L6.7 19.1L6.8 18.8L6.9 18.5L7 18.2L7.2 17.9L7.4 17.7L7.6 17.4L7.8 17.2L8 17L8.2 16.8L8.4 16.6L8.6 16.3Z" },
];
// hlava palmy = měsíc: stejný velký kruh v obou stavech, mění se jen listy a krátery
const R = 10.5;
const CRATERS = [
  { cx: 14.8, cy: 15.5, r: 1.8 },
  { cx: 20.8, cy: 20.3, r: 2.3 },
  { cx: 19.9, cy: 13.2, r: 1.15 },
  { cx: 15.4, cy: 21.2, r: 0.95 },
];

/**
 * Slunce = palma: velký kruh (stejný jako měsíc) a po stranách dva trsy převislých listů, které se v klidu pohupují
 * ve vánku. Do tmy je poryv nadzvedne, pak se sklopí dolů a zalezou za kruh – zbude úplný měsíc s krátery.
 * Do světla listy vystřelí zpoza boků a dopruží do převisu. Stránka se přebarví kruhem od tlačítka (View Transitions).
 */
export default function ThemeToggle({ theme, onToggle }: { theme: Theme; onToggle: () => void }) {
  const reduce = useReducedMotion();
  const dark = theme === "dark";
  // poryv větru (animace listů) až po prvním klepnutí – při načtení stránky stojí palma/měsíc v klidu
  const [wind, setWind] = useState(false);

  const click = (event: MouseEvent<HTMLButtonElement>) => {
    setWind(true);
    const doc = document as ViewTransitionDocument;
    if (reduce || !doc.startViewTransition) {
      onToggle();
      return;
    }
    const box = event.currentTarget.getBoundingClientRect();
    const x = box.left + box.width / 2;
    const y = box.top + box.height / 2;
    const radius = Math.hypot(Math.max(x, innerWidth - x), Math.max(y, innerHeight - y));
    const transition = doc.startViewTransition(() => flushSync(onToggle));
    transition.ready.then(() => {
      document.documentElement.animate(
        { clipPath: [`circle(0px at ${x}px ${y}px)`, `circle(${radius}px at ${x}px ${y}px)`] },
        { duration: 520, easing: "cubic-bezier(.22,1,.36,1)", pseudoElement: "::view-transition-new(root)" },
      );
    }).catch(() => { /* přechod přerušen, vzhled je už přepnutý */ });
  };

  return (
    <button type="button" className="theme-toggle" onClick={click} aria-label={dark ? "Přepnout na světlý vzhled" : "Přepnout na tmavý vzhled"}>
      <svg className="palm-sun" data-mode={dark ? "moon" : "sun"} data-wind={wind || undefined} width="44" height="36" viewBox="-4 0 44 36" aria-hidden="true">
        <g className="palm-sun__all">
          {FRONDS.map(({ dir, d }, index) => (
            <g key={index} className="palm-sun__sway" style={{ ["--i" as string]: index, ["--dir" as string]: dir }}>
              <path className="palm-sun__frond" d={d} style={{ ["--i" as string]: index, ["--dir" as string]: dir }} />
            </g>
          ))}
          <circle className="palm-sun__core" cx="18" cy="18" r={R} />
          {CRATERS.map((crater, index) => (
            <circle key={index} className="palm-sun__crater" {...crater} style={{ ["--i" as string]: index }} />
          ))}
        </g>
      </svg>
    </button>
  );
}
