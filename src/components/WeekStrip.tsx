import { memo } from "react";

import { formatNumber } from "@/lib/format";
import type { WeekDay } from "@/lib/week";

interface Props {
  days: WeekDay[];
  /** doporučeno na den pro dnešek a zbývající dny */
  recommended: number;
  selected?: string;
  onSelect?: (key: string) => void;
}

const ratio = (value: number, of: number) => Math.max(0, Math.min(1, value / Math.max(1, of)));
const STATUS_LABEL = { past: "zapsáno", unlogged: "nezapsáno", today: "dnes", future: "zbývá" } as const;

/**
 * Podpisový prvek: týdenní pásek. 7 svislých kapslí Po–Ne, výška náplně = snědeno (společné měřítko týdne, čárka = cíl dne).
 * Dnešek v akcentu, budoucí dny jsou prázdné obrysy s tečkovaným doporučením, nezapsané dny šrafované.
 */
function WeekStrip({ days, recommended, selected, onSelect }: Props) {
  // společné měřítko pro celý týden (s rezervou nahoře), ať je vidět čára cíle i přejedený den
  const scale = Math.max(recommended, ...days.map((day) => Math.max(day.goal, day.eaten))) * 1.08;
  return (
    <div className="strip" role="group" aria-label="Týden po dnech">
      {days.map((day, index) => {
        const over = day.eaten - day.goal;
        const showTarget = day.status === "today" || day.status === "future";
        const top = day.status === "future" ? formatNumber(recommended, 0)
          : day.status === "unlogged" ? "–"
          : formatNumber(day.eaten, 0);
        return (
          <button
            key={day.key}
            type="button"
            className="strip__day"
            data-status={day.status}
            aria-pressed={selected === day.key}
            style={{ ["--i" as string]: index }}
            onClick={() => onSelect?.(day.key)}
            aria-label={`${day.label}: ${STATUS_LABEL[day.status]}${day.status === "future" ? `, doporučeno ${formatNumber(recommended, 0)} kcal` : day.status === "unlogged" ? "" : `, ${formatNumber(day.eaten, 0)} z ${formatNumber(day.goal, 0)} kcal`}`}
          >
            <span className="strip__top num">{top}</span>
            <span className="strip__capsule">
              <i className="strip__fill" style={{ ["--fill" as string]: ratio(day.eaten, scale).toFixed(3) }} />
              {/* budoucí dny a dnešek: tečkovaně doporučení; minulé dny: tenká čárka cíle dne */}
              <i className={showTarget ? "strip__target" : "strip__goal"} style={{ ["--at" as string]: ratio(showTarget ? recommended : day.goal, scale).toFixed(3) }} />
            </span>
            {over > 0 && day.status !== "future" ? <span className="strip__over num">+{formatNumber(over, 0)}</span> : <span className="strip__over" aria-hidden="true" />}
            <span className="strip__label">{day.label}</span>
          </button>
        );
      })}
    </div>
  );
}

export default memo(WeekStrip);

/** Zmenšený pásek pod kcal barem na Dnes: 7 tenkých kapslí vedle sebe. */
export const MiniStrip = memo(function MiniStrip({ days }: { days: WeekDay[] }) {
  return (
    <span className="mini-strip" aria-hidden="true">
      {days.map((day, index) => (
        <i key={day.key} data-status={day.status} style={{ ["--i" as string]: index }}>
          <b style={{ ["--fill" as string]: ratio(day.eaten, day.goal).toFixed(3) }} />
        </i>
      ))}
    </span>
  );
});
