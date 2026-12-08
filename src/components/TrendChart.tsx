import { useLayoutEffect, useMemo, useRef, useState, type PointerEvent } from "react";

import { addDays, diffDays, shortDate } from "@/lib/dates";
import { formatKg } from "@/lib/format";
import type { TrendPoint } from "@/lib/trend";

interface Props {
  series: TrendPoint[];
  target?: number;
  /** čára trendu až od třetího vážení; do té doby jen tečky */
  showLine: boolean;
}

const DAYS = 30;
const H = 132;
const PAD_Y = 10;
const PAD_X = 5;

/**
 * Graf váhy: tečky = skutečná vážení, plná čára = trend, čárkovaně cíl (jen když je blízko).
 * Posledních 30 dní. Tažením prstu / myši se ukáže hodnota dne (scrubber).
 */
export default function TrendChart({ series, target, showLine }: Props) {
  const box = useRef<HTMLDivElement>(null);
  const [width, setWidth] = useState(320);
  const [scrub, setScrub] = useState<number | null>(null);

  useLayoutEffect(() => {
    const el = box.current;
    if (!el) return;
    setWidth(el.clientWidth || 320);
    const observer = new ResizeObserver(() => setWidth(el.clientWidth || 320));
    observer.observe(el);
    return () => observer.disconnect();
  }, []);

  const data = useMemo(() => {
    const end = series[series.length - 1].date;
    const history = diffDays(series[0].date, end);
    if (history < 6) {
      // krátká historie: týdenní osa s váženími uprostřed, ať graf není prázdný s tečkou na kraji
      const from = addDays(series[0].date, -Math.floor((6 - history) / 2));
      return { from, last: addDays(from, 6), points: series };
    }
    // osa: posledních 30 dní; při kratší historii od prvního vážení
    const from = addDays(end, -Math.min(DAYS - 1, history));
    return { from, last: end, points: series.filter((point) => point.date >= from) };
  }, [series]);

  const { points, from, last } = data;
  const values = points.flatMap((point) => (point.weight !== undefined ? [point.weight, point.trend] : [point.trend]));
  const lo = Math.min(...values);
  const hi = Math.max(...values);
  // cíl jen když je blízko – jinak by z trendu udělal rovnou čáru
  const showTarget = target !== undefined && target >= lo - 1.5 && target <= hi + 1.5;
  const min = Math.min(lo, showTarget ? target! : lo) - 0.3;
  const max = Math.max(hi, showTarget ? target! : hi) + 0.3;
  const span = Math.max(1, diffDays(from, last));
  const x = (date: string) => PAD_X + (diffDays(from, date) / span) * (width - PAD_X * 2);
  const y = (value: number) => PAD_Y + (1 - (value - min) / Math.max(0.1, max - min)) * (H - PAD_Y * 2);
  const path = points.map((point, index) => `${index ? "L" : "M"}${x(point.date).toFixed(1)} ${y(point.trend).toFixed(1)}`).join(" ");
  const weighIns = points.filter((point) => point.weight !== undefined);

  const pick = (event: PointerEvent<HTMLDivElement>) => {
    const rect = event.currentTarget.getBoundingClientRect();
    const day = Math.round(((event.clientX - rect.left - PAD_X) / Math.max(1, rect.width - PAD_X * 2)) * span);
    const date = addDays(from, Math.max(0, Math.min(span, day)));
    const index = points.findIndex((point) => point.date >= date);
    setScrub(index === -1 ? points.length - 1 : index);
  };

  const active = scrub !== null ? points[scrub] : null;
  const first = points[0];
  const end = points[points.length - 1];

  return (
    <figure className="trend-chart">
      <div
        ref={box}
        className="trend-chart__plot"
        onPointerDown={(event) => { event.currentTarget.setPointerCapture(event.pointerId); pick(event); }}
        onPointerMove={(event) => { if (event.buttons || event.pointerType === "mouse") pick(event); }}
        onPointerUp={(event) => { if (event.pointerType !== "mouse") setScrub(null); }}
        onPointerLeave={() => setScrub(null)}
        onPointerCancel={() => setScrub(null)}
      >
        <svg width={width} height={H} viewBox={`0 0 ${width} ${H}`} role="img" aria-label={`Trend váhy od ${shortDate(first.date)} do ${shortDate(end.date)}: z ${formatKg(first.trend)} na ${formatKg(end.trend)} kg`}>
          {showTarget && <line className="tc-target" x1={0} x2={width} y1={y(target!)} y2={y(target!)} />}
          {weighIns.map((point, index) => (
            <circle key={point.date} className="tc-dot" cx={x(point.date)} cy={y(point.weight!)} r={2.6} style={{ ["--i" as string]: index }} />
          ))}
          {showLine && points.length > 1 && <path key={`${from}-${width > 0}`} className="tc-line" d={path} pathLength={1} />}
          {active && (
            <g className="tc-scrub">
              <line x1={x(active.date)} x2={x(active.date)} y1={0} y2={H} />
              {showLine && <circle cx={x(active.date)} cy={y(active.trend)} r={4} />}
            </g>
          )}
        </svg>
      </div>
      <figcaption className="weight-axis" aria-live="polite">
        {active ? (
          <>
            <span>{shortDate(active.date)}</span>
            <span className="tc-readout">{showLine && <>trend <b>{formatKg(active.trend)}</b></>}{active.weight !== undefined && <>{showLine ? " · " : ""}vážení <b>{formatKg(active.weight)}</b></>}{!showLine && active.weight === undefined && "bez vážení"}</span>
            <span aria-hidden="true" />
          </>
        ) : (
          <>
            <span>{shortDate(first.date)}</span>
            <span>{showTarget ? "čárkovaně cíl" : showLine ? "čára trend · tečky vážení" : "tečky = vážení"}</span>
            <span>{shortDate(end.date)}</span>
          </>
        )}
      </figcaption>
    </figure>
  );
}
