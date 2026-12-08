import { useMemo, useState } from "react";
import { ArrowLeft, ChevronLeft, ChevronRight, Pencil } from "lucide-react";

import EditGoalModal from "@/components/EditGoalModal";
import MealCard from "@/components/MealCard";
import Page from "@/components/Page";
import WeightSheet from "@/components/WeightSheet";
import { dateKey, formatNumber } from "@/lib/format";
import { sumMacros } from "@/lib/portion";
import { currentWeight, readProfile, readWeightLog, type WeightEntry } from "@/lib/profile-storage";
import type { MealEntry } from "@/types/nutrition";

interface Props {
  open: boolean;
  onExited: () => void;
  meals: MealEntry[];
  onClose: () => void;
  onOpenMeal: (meal: MealEntry) => void;
}

const WEEKDAYS = ["Po", "Út", "St", "Čt", "Pá", "So", "Ne"];

export default function History({ open, onExited, meals, onClose, onOpenMeal }: Props) {
  const today = dateKey(new Date());
  const [month, setMonth] = useState(() => new Date());
  const [selected, setSelected] = useState(today);
  const [editGoal, setEditGoal] = useState(false);
  const [weightOpen, setWeightOpen] = useState(false);
  const [revision, setRevision] = useState(0);

  const profile = useMemo(() => readProfile(), [revision]);
  const weights = useMemo(() => readWeightLog(), [revision]);
  const weight = useMemo(() => currentWeight(), [revision]);

  const year = month.getFullYear();
  const monthIndex = month.getMonth();
  const firstWeekday = (new Date(year, monthIndex, 1).getDay() + 6) % 7;
  const dayCount = new Date(year, monthIndex + 1, 0).getDate();
  const isCurrentMonth = year === new Date().getFullYear() && monthIndex === new Date().getMonth();

  const logged = useMemo(() => new Set(meals.map((meal) => meal.date)), [meals]);
  const dayMeals = useMemo(() => meals.filter((meal) => meal.date === selected).sort((a, b) => a.timestamp - b.timestamp), [meals, selected]);
  const dayTotal = sumMacros(dayMeals.map((meal) => meal.total));

  const target = profile?.target_weight_kg;
  const remaining = weight && target ? Math.abs(weight - target) : null;

  return (
    <Page open={open} label="Historie" onExited={onExited}>
      <div className="page__inner">
        <header className="page-header">
          <button type="button" className="icon-button" onClick={onClose} aria-label="Zpět"><ArrowLeft size={19} /></button>
          <h1><span className="gt">Historie</span></h1>
          <button type="button" className="icon-button" onClick={() => setEditGoal(true)} aria-label="Upravit cíle"><Pencil size={17} /></button>
        </header>

        <section className="weight" aria-label="Váha">
          {weight ? (
            <>
              <p className="weight__value"><strong>{formatNumber(weight)}</strong><span>kg</span></p>
              <p className="weight__meta">
                {target ? <>Cíl <b>{formatNumber(target)} kg</b>, zbývá {formatNumber(remaining ?? 0)} kg</> : "Cíl zatím nemáš."}
                {profile?.target_date && target ? <><br />do {new Date(`${profile.target_date}T12:00:00`).toLocaleDateString("cs-CZ", { day: "numeric", month: "long", year: "numeric" })}</> : null}
              </p>
              {weights.length >= 2 ? <WeightChart entries={weights} target={target} /> : <p className="weight__meta">Průběh uvidíš od druhého vážení.</p>}
            </>
          ) : (
            <p className="weight__meta" style={{ marginTop: 0 }}>Zatím žádná váha. Zapiš dnešní a nastav cíl.</p>
          )}
          <div className="weight-actions">
            <button type="button" className="text-button" onClick={() => setWeightOpen(true)}>Zapsat váhu</button>
            <button type="button" className="text-button text-button--muted" onClick={() => setEditGoal(true)}>Upravit cíle</button>
          </div>
        </section>

        <section className="calendar" aria-label="Kalendář">
          <div className="calendar__head">
            <button type="button" className="icon-button" onClick={() => setMonth(new Date(year, monthIndex - 1, 1))} aria-label="Předchozí měsíc"><ChevronLeft size={18} /></button>
            <h2>{month.toLocaleDateString("cs-CZ", { month: "long", year: "numeric" })}</h2>
            <button type="button" className="icon-button" onClick={() => setMonth(new Date(year, monthIndex + 1, 1))} aria-label="Další měsíc" disabled={isCurrentMonth} style={isCurrentMonth ? { opacity: 0.3 } : undefined}><ChevronRight size={18} /></button>
          </div>
          <div className="calendar__grid">
            {WEEKDAYS.map((weekday) => <span key={weekday}>{weekday}</span>)}
            {Array.from({ length: firstWeekday }, (_, index) => <i key={`empty-${index}`} />)}
            {Array.from({ length: dayCount }, (_, index) => {
              const key = `${year}-${String(monthIndex + 1).padStart(2, "0")}-${String(index + 1).padStart(2, "0")}`;
              const classes = [logged.has(key) ? "has-log" : "", selected === key ? "is-selected" : ""].filter(Boolean).join(" ");
              return (
                <button key={key} type="button" className={classes} onClick={() => setSelected(key)} aria-current={key === today ? "date" : undefined} aria-pressed={selected === key} disabled={key > today}>
                  {index + 1}
                </button>
              );
            })}
          </div>
        </section>

        <section className="day" aria-labelledby="day-title">
          <h2 className="day-title" id="day-title">{selected === today ? "Dnes" : new Date(`${selected}T12:00:00`).toLocaleDateString("cs-CZ", { weekday: "long", day: "numeric", month: "long" })}</h2>
          {dayMeals.length > 0 ? (
            <>
              <p className="day-sum"><b>{formatNumber(dayTotal.protein)} g</b> bílkovin, {formatNumber(dayTotal.kcal, 0)} kcal</p>
              <div className="rows">{dayMeals.map((meal) => <MealCard key={meal.id} meal={meal} onClick={() => onOpenMeal(meal)} />)}</div>
            </>
          ) : (
            <p className="quiet" style={{ borderTop: "1px solid var(--line)", marginTop: 12 }}>Pro tento den není nic zapsané.</p>
          )}
        </section>

      </div>

      <EditGoalModal open={editGoal} onClose={() => setEditGoal(false)} onSaved={() => setRevision((value) => value + 1)} />
      <WeightSheet open={weightOpen} onClose={() => setWeightOpen(false)} onSaved={() => setRevision((value) => value + 1)} />
    </Page>
  );
}

/** Průběh váhy: čára posledních 30 vážení, přerušovaná čára cíle, popisky min/max. */
function WeightChart({ entries, target }: { entries: WeightEntry[]; target?: number }) {
  const data = entries.slice(-30);
  const values = data.map((entry) => entry.weight_kg);
  // měřítko podle naměřených hodnot; cíl se kreslí, jen když je blízko (jinak by z trendu udělal rovnou čáru)
  const lo = Math.min(...values);
  const hi = Math.max(...values);
  const showTarget = target !== undefined && target >= lo - 1.5 && target <= hi + 1.5;
  const min = Math.min(lo, showTarget ? target! : lo) - 0.3;
  const max = Math.max(hi, showTarget ? target! : hi) + 0.3;
  const w = 300;
  const h = 100;
  const x = (index: number) => (data.length === 1 ? w / 2 : (index / (data.length - 1)) * w);
  const y = (value: number) => h - ((value - min) / Math.max(0.1, max - min)) * h;
  const points = data.map((entry, index) => `${x(index).toFixed(1)},${y(entry.weight_kg).toFixed(1)}`).join(" ");
  const first = new Date(`${data[0].date}T12:00:00`).toLocaleDateString("cs-CZ", { day: "numeric", month: "numeric" });
  const last = new Date(`${data[data.length - 1].date}T12:00:00`).toLocaleDateString("cs-CZ", { day: "numeric", month: "numeric" });

  return (
    <figure style={{ margin: 0 }}>
      <svg className="weight-chart" viewBox={`0 -4 ${w} ${h + 8}`} preserveAspectRatio="none" role="img" aria-label={`Váha od ${first} do ${last}, z ${formatNumber(values[0])} na ${formatNumber(values[values.length - 1])} kg`}>
        {showTarget && <line className="wc-target" x1="0" x2={w} y1={y(target!)} y2={y(target!)} />}
        <polyline className="wc-line" points={points} />
      </svg>
      <figcaption className="weight-axis">
        <span>{first}</span>
        <span>{showTarget ? "čárkovaně cíl" : `${formatNumber(lo)} až ${formatNumber(hi)} kg`}</span>
        <span>{last}</span>
      </figcaption>
    </figure>
  );
}
