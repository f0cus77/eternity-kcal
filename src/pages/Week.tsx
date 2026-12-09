import { forwardRef, useEffect, useMemo, useRef, useState } from "react";
import { ArrowLeft, ChevronLeft, ChevronRight, Pencil } from "lucide-react";

import GoalsSheet from "@/components/GoalsSheet";
import MealCard from "@/components/MealCard";
import Page from "@/components/Page";
import RollingNumber from "@/components/RollingNumber";
import TrendChart from "@/components/TrendChart";
import UndoToast, { type Notice } from "@/components/UndoToast";
import WeekStrip from "@/components/WeekStrip";
import WeightSheet from "@/components/WeightSheet";
import { isNative, nativeGoals, nativeWeight } from "@/lib/native";
import { useUserSettings } from "@/hooks/useUserSettings";
import { useWeekData } from "@/hooks/useWeek";
import { addDays, isoWeek, longDate, parseKey, shortDate } from "@/lib/dates";
import { formatDelta, formatKg, formatNumber, plural } from "@/lib/format";
import { REVIEW_SEEN_KEY, weekReview, type WeekReview } from "@/lib/review";
import { estimateTdee, MIN_DIFFERENCE, MIN_LOGGED_DAYS, MIN_WEIGH_INS, recommendGoal, targetPace } from "@/lib/smart-goal";
import { safeSet } from "@/lib/storage";
import { estimateTarget, trendPace } from "@/lib/trend";
import type { MealEntry } from "@/types/nutrition";

interface Props {
  open: boolean;
  focus?: "review";
  onExited: () => void;
  meals: MealEntry[];
  onClose: () => void;
  onOpenMeal: (meal: MealEntry) => void;
}

const WEEKDAYS = ["Po", "Út", "St", "Čt", "Pá", "So", "Ne"];
const nb = (text: string) => text.replace(/ ([aikosuvz]) /gi, " $1 ");

/** Týden (dřív Historie): zbývá tento týden + pásek → trend váhy → chytrý cíl → review → kalendář a jídla dne. */
export default function Week({ open, focus, onExited, meals, onClose, onOpenMeal }: Props) {
  const week = useWeekData(meals);
  const { today, goals, activity, body, totals, series, budget, hasTrend, trendNow } = week;
  const { updateGoals } = useUserSettings();
  const [month, setMonth] = useState(() => new Date());
  const [selected, setSelected] = useState(today);
  const [goalsOpen, setGoalsOpen] = useState(false);
  const [weightOpen, setWeightOpen] = useState(false);
  // po uložení v nativním panelu znovu vykreslit (váhy a profil se čtou z úložiště)
  const [, refresh] = useState(0);
  const openGoals = () => (isNative() ? nativeGoals().then(() => refresh((n) => n + 1)) : setGoalsOpen(true));
  const openWeight = () => (isNative() ? nativeWeight().then(() => refresh((n) => n + 1)) : setWeightOpen(true));
  const [notice, setNotice] = useState<Notice | null>(null);
  const noticeTimer = useRef(0);
  const previousKcal = useRef(goals.kcal);
  const reviewRef = useRef<HTMLElement>(null);
  const dayRef = useRef<HTMLElement>(null);

  // review minulého týdne je vidět → pondělní řádek na Dnes zmizí
  const lastMonday = addDays(budget.monday, -7);
  useEffect(() => { if (open) safeSet(REVIEW_SEEN_KEY, isoWeek(lastMonday)); }, [open, lastMonday]);
  useEffect(() => {
    if (open && focus === "review") requestAnimationFrame(() => reviewRef.current?.scrollIntoView({ block: "start" }));
  }, [open, focus]);

  // ── trend váhy ──
  const pace = useMemo(() => trendPace(series), [series]);
  const target = body.profile?.target_weight_kg;
  const estimate = trendNow !== null ? estimateTarget(trendNow, pace, target, series[series.length - 1].date) : null;

  // ── chytrý cíl ──
  const tdee = useMemo(() => estimateTdee(totals, body.weights, series, today), [totals, body.weights, series, today]);
  const goalPace = targetPace(body.profile, trendNow ?? body.weight ?? 0, today);
  const recommended = tdee.status === "ready" ? recommendGoal(tdee.tdee, goalPace.kgPerWeek) : null;

  // ── review ──
  const hasHistory = useMemo(() => meals.some((meal) => meal.date < budget.monday), [meals, budget.monday]);
  const reviewArgs = { totals, activity, baseKcal: goals.kcal, proteinGoal: goals.protein, weightKg: body.weight, series };
  const lastReview = useMemo(() => weekReview({ monday: lastMonday, ...reviewArgs }), [lastMonday, totals, activity, goals.kcal, goals.protein, body.weight, series]); // eslint-disable-line react-hooks/exhaustive-deps
  const now = new Date();
  const sundayEvening = now.getDay() === 0 && now.getHours() >= 18;
  const thisReview = useMemo(() => (sundayEvening ? weekReview({ monday: budget.monday, partial: true, ...reviewArgs }) : null), [sundayEvening, budget.monday, totals, activity, goals.kcal, goals.protein, body.weight, series]); // eslint-disable-line react-hooks/exhaustive-deps

  // ── kalendář ──
  const year = month.getFullYear();
  const monthIndex = month.getMonth();
  const firstWeekday = (new Date(year, monthIndex, 1).getDay() + 6) % 7;
  const dayCount = new Date(year, monthIndex + 1, 0).getDate();
  const isCurrentMonth = year === now.getFullYear() && monthIndex === now.getMonth();
  const dayMeals = useMemo(() => meals.filter((meal) => meal.date === selected).sort((a, b) => a.timestamp - b.timestamp), [meals, selected]);
  const dayTotal = totals.get(selected);
  const daySteps = activity[selected]?.steps ?? 0;
  const selectedInWeek = budget.days.find((day) => day.key === selected);

  const selectDay = (key: string) => {
    setSelected(key);
    const date = parseKey(key);
    setMonth(new Date(date.getFullYear(), date.getMonth(), 1));
  };

  const applyGoal = (kcal: number) => {
    previousKcal.current = goals.kcal;
    updateGoals({ ...goals, kcal });
    setNotice({ text: `Denní cíl ${formatNumber(kcal, 0)} kcal.`, id: `goal-${Date.now()}` });
    window.clearTimeout(noticeTimer.current);
    noticeTimer.current = window.setTimeout(() => setNotice(null), 4200);
  };
  const undoGoal = () => {
    updateGoals({ ...goals, kcal: previousKcal.current });
    setNotice(null);
  };

  const { remaining } = budget;

  return (
    <Page open={open} label="Týden" onExited={onExited}>
      <div className="page__inner">
        <header className="page-header">
          <button type="button" className="icon-button" onClick={onClose} aria-label="Zpět"><ArrowLeft size={19} /></button>
          <h1><span className="gt">Týden</span></h1>
          <button type="button" className="icon-button" onClick={openGoals} aria-label="Upravit cíle"><Pencil size={17} /></button>
        </header>

        {/* 1. zbývá tento týden + pásek */}
        <section className="budget" aria-labelledby="budget-title">
          <p className="eyebrow" id="budget-title">{remaining >= 0 ? "Zbývá tento týden" : "Tento týden přes rozpočet"}</p>
          <p className="big-number"><strong className="num"><RollingNumber value={Math.abs(remaining)} digits={0} /></strong><span>kcal</span></p>
          <p className="meta num">
            {budget.floored
              ? <>Drž aspoň <b>{formatNumber(budget.recommended, 0)}</b> denně. Nehladověj kvůli sobotě, zbytek se rozloží i do dalšího týdne.</>
              : <>Dnes doporučeno <b>{formatNumber(budget.recommended, 0)}</b> kcal{budget.daysLeft > 1 ? `, stejně tak ${budget.daysLeft - 1} ${plural(budget.daysLeft - 1, "další den", "další dny", "dalších dní")}` : ""}.</>}
          </p>
          <WeekStrip days={budget.days} recommended={budget.recommended} selected={selected} onSelect={selectDay} />
          {selectedInWeek && (
            <p className="strip-detail num">
              <b>{WEEKDAYS[budget.days.indexOf(selectedInWeek)]} {shortDate(selectedInWeek.key)}</b>
              {selectedInWeek.status === "future" ? <> · doporučeno {formatNumber(budget.recommended, 0)} kcal</>
                : selectedInWeek.status === "unlogged" ? <> · nezapsáno, do rozpočtu se nepočítá</>
                : <> · {formatNumber(selectedInWeek.eaten, 0)} z {formatNumber(selectedInWeek.goal, 0)} kcal · {formatNumber(selectedInWeek.protein, 0)} g bílkovin</>}
            </p>
          )}
          {meals.length > 0 && budget.days.some((day) => day.status === "unlogged") && <p className="meta meta--small">Šrafovaně = nezapsaný den. Do rozpočtu se nepočítá, ať nedělá falešnou rezervu.</p>}
          {meals.length === 0 && <p className="meta">Obrysy jsou rozpočet na každý den. Jak budeš zapisovat jídla, pásek se začne plnit.</p>}
        </section>

        {/* 2. trend váhy */}
        <section className="block" aria-labelledby="trend-title">
          <p className="eyebrow" id="trend-title">Trend váhy</p>
          {body.weights.length === 0 ? (
            <p className="meta meta--lead">{nb("Zvaž se ráno po probuzení. Trend uvidíš od třetího vážení.")}</p>
          ) : (
            <>
              <p className="big-number">
                <strong className="num">{formatKg(hasTrend && trendNow !== null ? trendNow : body.weights[body.weights.length - 1].weight_kg)}</strong>
                <span>kg{hasTrend ? " trend" : ", poslední vážení"}</span>
              </p>
              <p className="meta num">
                {!hasTrend
                  ? <>Trend od třetího vážení – {body.weights.length === 1 ? "ještě dvě" : "ještě jedno"}.</>
                  : pace === null ? <>Tempo ukážu po týdnu vážení.</>
                  : <><b>{formatDelta(pace, 1)} kg</b> týdně</>}
                {hasTrend && target ? (
                  estimate?.kind === "date" ? <> · cíl {formatKg(target)} kg kolem {longDate(estimate.date)} <span className="faint">(odhad)</span></>
                  : estimate?.kind === "reached" ? <> · cíl {formatKg(target)} kg je tady</>
                  : estimate?.kind === "off" ? <> · tímhle tempem cíl {formatKg(target)} kg nevychází</>
                  : null
                ) : null}
              </p>
              <TrendChart series={series} target={target} showLine={hasTrend} />
            </>
          )}
          <div className="weight-actions">
            <button type="button" className="text-button" onClick={openWeight}>Zapsat váhu</button>
          </div>
        </section>

        {/* 3. chytrý cíl */}
        <section className="block" aria-labelledby="smart-title">
          <p className="eyebrow" id="smart-title">Chytrý cíl</p>
          {tdee.status === "learning" ? (
            <>
              <p className="meta meta--lead">
                Chytrý cíl se učí. Ještě {tdee.needDays > 0 && <>{tdee.needDays} {plural(tdee.needDays, "den", "dny", "dní")} zápisů</>}{tdee.needDays > 0 && tdee.needWeighIns > 0 && " a "}{tdee.needWeighIns > 0 && <>{tdee.needWeighIns} {plural(tdee.needWeighIns, "vážení", "vážení", "vážení")}</>}.
              </p>
              <div className="learn-dots" aria-label={`Zapsané dny ${Math.min(tdee.loggedDays, MIN_LOGGED_DAYS)} z ${MIN_LOGGED_DAYS}, vážení ${Math.min(tdee.weighIns, MIN_WEIGH_INS)} z ${MIN_WEIGH_INS}`}>
                <span>{Array.from({ length: MIN_LOGGED_DAYS }, (_, i) => <i key={i} data-on={i < tdee.loggedDays || undefined} />)}</span>
                <span>{Array.from({ length: MIN_WEIGH_INS }, (_, i) => <i key={i} data-on={i < tdee.weighIns || undefined} data-kind="weight" />)}</span>
              </div>
              <p className="learn-legend"><span>zapsané dny za 3 týdny</span><span>vážení</span></p>
            </>
          ) : recommended !== null && Math.abs(recommended - goals.kcal) >= MIN_DIFFERENCE ? (
            <>
              <p className="smart-sentence">
                Udržuješ při <b className="num">~{formatNumber(Math.round(tdee.tdee / 10) * 10, 0)} kcal</b>. {Math.abs(goalPace.kgPerWeek) < 0.05 ? "Na udržení" : `Pro ${formatDelta(goalPace.kgPerWeek, 1)} kg týdně`} nastav <b className="num">{formatNumber(recommended, 0)}</b>.
              </p>
              <p className="meta">
                Odhad z {tdee.loggedDays} zapsaných dní: jedl jsi průměrně {formatNumber(Math.round(tdee.avgIntake / 10) * 10, 0)} kcal a trend se pohnul o {formatDelta(tdee.deltaKg, 1)} kg.
                {goalPace.source === "profile" ? goalPace.capped ? " Tempo k cíli je ořezané na 1 % váhy týdně." : ` Tempo podle cíle ${formatKg(target ?? 0)} kg.` : " Bez cílové váhy počítám s −0,5 kg týdně."}
              </p>
              <button type="button" className="button-primary smart-apply" onClick={() => applyGoal(recommended)}>Použít {formatNumber(recommended, 0)} kcal</button>
            </>
          ) : (
            <p className="meta meta--lead">
              Udržuješ při ~{formatNumber(Math.round((tdee.status === "ready" ? tdee.tdee : 0) / 10) * 10, 0)} kcal (odhad). Tvůj cíl {formatNumber(goals.kcal, 0)} kcal {Math.abs(goalPace.kgPerWeek) < 0.05 ? "na udržení" : `na ${formatDelta(goalPace.kgPerWeek, 1)} kg týdně`} sedí.
            </p>
          )}
        </section>

        {/* 4. review */}
        {thisReview && <ReviewBlock review={thisReview} title="Tento týden zatím" />}
        {hasHistory && <ReviewBlock review={lastReview} title="Minulý týden" ref={reviewRef} />}

        {/* 5. kalendář + jídla dne */}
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
              const classes = [totals.has(key) ? "has-log" : "", selected === key ? "is-selected" : ""].filter(Boolean).join(" ");
              return (
                <button key={key} type="button" className={classes} onClick={() => { setSelected(key); dayRef.current?.scrollIntoView({ block: "nearest" }); }} aria-current={key === today ? "date" : undefined} aria-pressed={selected === key} disabled={key > today}>
                  {index + 1}
                </button>
              );
            })}
          </div>
        </section>

        <section className="day" aria-labelledby="day-title" ref={dayRef}>
          <h2 className="day-title" id="day-title">{selected === today ? "Dnes" : parseKey(selected).toLocaleDateString("cs-CZ", { weekday: "long", day: "numeric", month: "long" })}</h2>
          {dayMeals.length > 0 ? (
            <>
              <p className="day-sum num"><b>{formatNumber(dayTotal?.protein ?? 0)} g</b> bílkovin, {formatNumber(dayTotal?.kcal ?? 0, 0)} kcal{daySteps > 0 ? `, ${formatNumber(daySteps, 0)} kroků` : ""}</p>
              <div className="rows">{dayMeals.map((meal) => <MealCard key={meal.id} meal={meal} onClick={() => onOpenMeal(meal)} />)}</div>
            </>
          ) : (
            <p className="quiet" style={{ borderTop: "1px solid var(--line)", marginTop: 12 }}>Pro tento den není nic zapsané.</p>
          )}
        </section>
      </div>

      <GoalsSheet open={goalsOpen} onClose={() => setGoalsOpen(false)} />
      <WeightSheet open={weightOpen} onClose={() => setWeightOpen(false)} />
      <div className="page-toast"><UndoToast notice={notice} onUndo={undoGoal} /></div>
    </Page>
  );
}


const ReviewBlock = forwardRef<HTMLElement, { review: WeekReview; title: string }>(function ReviewBlock({ review, title }, ref) {
  const range = `${shortDate(review.monday)}–${shortDate(review.sunday)}`;
  return (
    <section className="block review" aria-labelledby={`review-${review.monday}`} ref={ref}>
      <p className="eyebrow" id={`review-${review.monday}`}>{title} <span className="faint num">{range}</span></p>
      <p className="review__verdict">{review.verdict}</p>
      {review.loggedDays > 0 && (
        <dl className="review__facts num">
          <div><dt>Průměr na zapsaný den</dt><dd><b>{formatNumber(review.avgKcal ?? 0, 0)}</b> z {formatNumber(review.avgGoal ?? 0, 0)} kcal</dd></div>
          <div><dt>Bílkoviny splněné</dt><dd><b>{review.proteinDays}</b>/7 dní</dd></div>
          <div><dt>Trend váhy</dt><dd>{review.trendDelta !== null ? <><b>{formatDelta(review.trendDelta, 1)}</b> kg</> : "zatím není"}</dd></div>
          <div><dt>Zapsáno</dt><dd><b>{review.loggedDays}</b>/7 dní{review.steps > 0 ? ` · ${formatNumber(review.steps, 0)} kroků` : ""}</dd></div>
        </dl>
      )}
    </section>
  );
});
