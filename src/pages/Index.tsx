import { useEffect, useMemo, useRef, useState } from "react";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";
import { CalendarDays, Check, ChevronRight, Footprints, Plus, SlidersHorizontal, UtensilsCrossed } from "lucide-react";

import GlassSlider from "@/components/GlassSlider";
import GoalsSheet from "@/components/GoalsSheet";
import GramPicker, { amountLabel } from "@/components/GramPicker";
import LiquidBar from "@/components/LiquidBar";
import { MascotDock, type MascotState } from "@/components/Mascot";
import MealCard, { mealName } from "@/components/MealCard";
import RollingNumber from "@/components/RollingNumber";
import UndoToast, { type Notice } from "@/components/UndoToast";
import WeightSheet from "@/components/WeightSheet";
import { haptic, hasNativeLists, isNative, NATIVE_ROW_HEIGHT, nativeGoals, nativeGrams, nativeSteps, nativeWeight, setNativeList, syncNativeToday } from "@/lib/native";
import { generateId } from "@/lib/generate-id";
import { MiniStrip } from "@/components/WeekStrip";
import type { Theme } from "@/hooks/useTheme";
import { useUserSettings } from "@/hooks/useUserSettings";
import { useStorageError, useWeekData } from "@/hooks/useWeek";
import { activityBonus, stepsKcal, strengthKcal } from "@/lib/activity";
import { addDays, isoWeek, weekDays } from "@/lib/dates";
import { formatDelta, formatKg, formatNumber } from "@/lib/format";
import { itemFrom, macrosFor, mealFromItems, quickSources, sumMacros, type PortionSource } from "@/lib/portion";
import { readWeightLog } from "@/lib/profile-storage";
import { REVIEW_SEEN_KEY } from "@/lib/review";
import { kv } from "@/lib/storage";
import { trendAt, trendSeries } from "@/lib/trend";
import { useNutritionStore } from "@/store/useNutritionStore";
import { pickTreat } from "@/lib/treats";
import type { CustomFood, MealEntry } from "@/types/nutrition";

const STEP_PRESETS = [5000, 8000, 10000, 15000];
const STEPS_MAX = 30000;

interface IndexProps {
  meals: MealEntry[];
  customFoods: CustomFood[];
  onSaveMeal: (meal: MealEntry) => void | Promise<void>;
  removeMeal: (id: string) => void;
  onOpenMeal: (meal: MealEntry) => void;
  onAddFood: () => void;
  /** otevře Týden; "review" = rovnou na review minulého týdne */
  onOpenWeek: (focus?: "review") => void;
  onOpenFoods: () => void;
  composerOpen: boolean;
  intro: boolean;
  onIntroDone: () => void;
  /** maskot se právě mění v okno (nebo okno zpět v maskota) */
  morph: boolean;
  fedPulse: number;
  theme: Theme;
}

export default function Index({ meals, customFoods, onSaveMeal, removeMeal, onOpenMeal, onAddFood, onOpenWeek, onOpenFoods, composerOpen, intro, onIntroDone, morph, fedPulse, theme }: IndexProps) {
  const { settings } = useUserSettings();
  const [openQuick, setOpenQuick] = useState<string | null>(null);
  const [amounts, setAmounts] = useState<Record<string, number>>({});
  const [notice, setNotice] = useState<Notice | null>(null);
  const noticeTimer = useRef(0);
  const [goalOpen, setGoalOpen] = useState(false);
  const [weightOpen, setWeightOpen] = useState(false);
  const [stepsOpen, setStepsOpen] = useState(false);
  // po zapsání váhy: na 3 s místo čipu věta s trendem
  const [weighFlash, setWeighFlash] = useState<string | null>(null);
  const flashTimer = useRef(0);
  const reduce = useReducedMotion();
  const storageError = useStorageError();
  // náhodné oblíbené jídlo pro hero; po každém zápisu (fedPulse) se vylosuje další
  const [treatSeed] = useState(() => Math.floor(Math.random() * 1000));

  const now = new Date();
  const week = useWeekData(meals);
  const todayKey = week.today;
  const todayActivity = week.activity[todayKey];
  const toggleStrength = useNutritionStore((state) => state.toggleStrength);
  const setSteps = useNutritionStore((state) => state.setSteps);
  const weight = week.body.weight;
  const steps = todayActivity?.steps ?? 0;
  const stepsBonus = stepsKcal(steps, weight);
  const dayMeals = useMemo(() => meals.filter((meal) => meal.date === todayKey).sort((a, b) => b.timestamp - a.timestamp), [meals, todayKey]);
  const totals = useMemo(() => sumMacros(dayMeals.map((meal) => meal.total)), [dayMeals]);
  const quick = useMemo(() => quickSources(meals, customFoods), [meals, customFoods]);

  const goalProtein = Math.max(1, settings.goals.protein);
  const proteinDone = totals.protein >= goalProtein;
  // dnešní cíl = běžný den + trénink a kroky, pokud jsou dnes odškrtnuté
  const kcalGoal = settings.goals.kcal + activityBonus(todayActivity, weight);
  const kcalLeft = Math.round(kcalGoal - totals.kcal);
  // iOS: dnešek pro widget na ploše a připomínky „zapiš jídlo“
  const lastMealAt = dayMeals[0]?.timestamp;
  useEffect(() => {
    syncNativeToday({ date: todayKey, kcal: Math.round(totals.kcal), kcalGoal: Math.round(kcalGoal), protein: Math.round(totals.protein * 10) / 10, proteinGoal: goalProtein, lastMealAt });
  }, [todayKey, totals.kcal, totals.protein, kcalGoal, goalProtein, lastMealAt]);

  const mood: MascotState = proteinDone ? "success" : dayMeals.length ? "progress" : "calm";

  // zbývající kcal přepočtené na oblíbené jídlo (počty a kcal v lib/treats.ts)
  const treat = pickTreat(kcalLeft, treatSeed + fedPulse);

  const hero = treat
    ? <>Ještě můžeš zprasit <em>{treat.count}</em> {treat.label}.</>
    : <>Dnešní limit je plný.</>;

  const amountOf = (source: PortionSource) => amounts[source.key] ?? source.defaultAmount;

  const logQuick = async (source: PortionSource, override?: number) => {
    const amount = override ?? amountOf(source);
    haptic("medium");
    const meal = mealFromItems([itemFrom(source, amount)], todayKey);
    await onSaveMeal(meal);
    setOpenQuick(null);
    setNotice({ text: `${source.name}, ${amountLabel(source, amount)}. Zapsáno.`, id: meal.id });
    window.clearTimeout(noticeTimer.current);
    noticeTimer.current = window.setTimeout(() => setNotice(null), 4200);
  };

  // v iOS appce: nativní panel místo rozbalovacího výběru gramů
  const openNativeQuick = async (source: PortionSource) => {
    const result = await nativeGrams(source, amountOf(source), "Zapsat");
    if (!result) return;
    setAmounts((current) => ({ ...current, [source.key]: result.amount }));
    if (result.log) await logQuick(source, result.amount);
  };

  const openWeight = () => {
    if (!isNative()) return setWeightOpen(true);
    nativeWeight().then((kg) => { if (kg !== null) weighed(kg); });
  };

  const openSteps = () => {
    if (!isNative()) return setStepsOpen((open) => !open);
    nativeSteps(steps).then((value) => { if (value !== null) setSteps(todayKey, value); });
  };

  const openGoals = () => {
    if (!isNative()) return setGoalOpen(true);
    nativeGoals();
  };

  const undo = () => {
    if (notice?.restore) onSaveMeal(notice.restore as MealEntry);
    else if (notice) removeMeal(notice.id);
    setNotice(null);
  };

  const flash = (next: Notice) => {
    setNotice(next);
    window.clearTimeout(noticeTimer.current);
    noticeTimer.current = window.setTimeout(() => setNotice(null), 4200);
  };

  // ── iOS appka: řádky Dnes a Rychle zapsat kreslí nativní List (swipe akce, menu) ──
  const nativeLists = hasNativeLists();
  const addCustomFood = useNutritionStore((state) => state.addCustomFood);
  const listActions = useRef<{ today: (id: string, action: string) => void; quick: (id: string, action: string) => void }>({ today: () => {}, quick: () => {} });
  listActions.current.today = (id, action) => {
    const meal = dayMeals.find((entry) => entry.id === id);
    if (!meal) return;
    if (action === "open") onOpenMeal(meal);
    else if (action === "delete") {
      removeMeal(meal.id);
      flash({ text: `${mealName(meal)}. Smazáno.`, id: `del-${meal.id}`, restore: meal });
    } else if (action === "repeat") {
      const copy: MealEntry = { ...meal, id: generateId(), date: todayKey, timestamp: Date.now(), items: meal.items.map((item) => ({ ...item, id: generateId() })) };
      onSaveMeal(copy);
      flash({ text: `${mealName(meal)}. Zapsáno znovu.`, id: copy.id });
    } else if (action === "saveFood") {
      const grams = meal.items.reduce((sum, item) => sum + (item.grams ?? 0), 0);
      addCustomFood({
        id: generateId(), name: mealName(meal), macrosPerServing: meal.total,
        unit: grams > 0 ? "grams" : "serving", servingGrams: grams > 0 ? Math.round(grams) : undefined, maxServings: grams > 0 ? undefined : 4,
      });
      setNotice(null);
    }
  };
  listActions.current.quick = (id, action) => {
    const source = quick.find((entry) => entry.key === id);
    if (!source) return;
    if (action === "log") logQuick(source);
    else if (action === "amount") openNativeQuick(source);
  };
  const time = (timestamp: number) => new Date(timestamp).toLocaleTimeString("cs-CZ", { hour: "2-digit", minute: "2-digit" });
  const todayRows = useMemo(() => dayMeals.map((meal) => {
    const grams = meal.items.reduce((sum, item) => sum + (item.grams ?? 0), 0);
    const ml = meal.items.reduce((sum, item) => sum + (item.ml ?? 0), 0);
    const protein = meal.total.protein;
    return {
      id: meal.id, title: mealName(meal), trailing: time(meal.timestamp),
      badge: protein > 0 ? formatNumber(protein, protein >= 100 ? 0 : 1) : "–",
      subtitle: `${grams > 0 ? `${formatNumber(grams, 0)} g · ` : ""}${ml > 0 ? `${formatNumber(ml, 0)} ml · ` : ""}${formatNumber(meal.total.kcal, 0)} kcal`,
    };
  }), [dayMeals]);
  const quickRows = useMemo(() => quick.map((source) => {
    const amount = amounts[source.key] ?? source.defaultAmount;
    const preview = macrosFor(source, amount);
    return {
      id: source.key, title: source.name,
      badge: preview.protein > 0 ? formatNumber(preview.protein, preview.protein >= 100 ? 0 : 1) : "–",
      subtitle: `${amountLabel(source, amount)} · ${formatNumber(preview.kcal, 0)} kcal`,
    };
  }), [quick, amounts]);
  useEffect(() => {
    if (!nativeLists) return;
    return setNativeList("today", todayRows, (id, action) => listActions.current.today(id, action));
  }, [nativeLists, todayRows]);
  useEffect(() => {
    if (!nativeLists) return;
    return setNativeList("quick", quickRows, (id, action) => listActions.current.quick(id, action));
  }, [nativeLists, quickRows]);

  const weighed = (kg: number) => {
    const series = trendSeries(readWeightLog());
    const count = series.filter((point) => point.weight !== undefined).length;
    const trend = series[series.length - 1]?.trend ?? kg;
    const weekAgo = trendAt(series, addDays(todayKey, -7));
    setWeighFlash(count >= 3
      ? `Trend ${formatKg(trend)} kg${weekAgo !== null ? ` (${formatDelta(trend - weekAgo)} tento týden)` : ""}`
      : `Zapsáno ${formatKg(kg)} kg. Trend od třetího vážení.`);
    window.clearTimeout(flashTimer.current);
    flashTimer.current = window.setTimeout(() => setWeighFlash(null), 3000);
  };

  // pondělí: review minulého týdne je hotové (zmizí po otevření Týdne – příznak na ISO týden)
  const lastMonday = addDays(week.budget.monday, -7);
  const reviewWeek = isoWeek(lastMonday);
  const showReviewLine = now.getDay() === 1 && weekDays(lastMonday).some((key) => week.totals.has(key)) && kv.getItem(REVIEW_SEEN_KEY) !== reviewWeek;
  const showWeighChip = !week.weighedToday && !weighFlash;
  const { remaining, recommended, days } = week.budget;
  const chipSpring = reduce ? { duration: 0 } : { type: "spring" as const, stiffness: 520, damping: 34 };

  return (
    <main className="screen">
      <div className="screen__inner">
        <header className="today-header">
          <div>
            <p className="brand">Eternity</p>
            <p className="today-date">{now.toLocaleDateString("cs-CZ", { weekday: "long", day: "numeric", month: "long" })}</p>
          </div>
        </header>

        {storageError && <p className="inline-error" role="alert">Poslední změna se neuložila, úložiště prohlížeče je plné. Zapsané zůstane jen do zavření appky.</p>}

        {(showWeighChip || weighFlash || showReviewLine) && (
          <div className="morning" aria-live="polite">
            <AnimatePresence mode="popLayout" initial={false}>
              {showWeighChip && (
                <motion.button key="weigh" type="button" className="morning__chip" data-glass="weigh" data-glass-kind="pill" data-glass-icon="scalemass" data-glass-label="Zvážit se" onClick={openWeight} initial={{ opacity: 0, scale: 0.92 }} animate={{ opacity: 1, scale: 1 }} exit={{ opacity: 0, scale: 0.9 }} transition={chipSpring}>
                  <i aria-hidden="true" />Zvážit se
                </motion.button>
              )}
              {weighFlash && (
                <motion.p key="flash" className="morning__flash num" initial={{ opacity: 0, y: 6 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0 }} transition={chipSpring}>
                  <Check size={14} strokeWidth={3} aria-hidden="true" />{weighFlash}
                </motion.p>
              )}
              {showReviewLine && (
                <motion.button key="review" type="button" className="morning__chip morning__chip--quiet" onClick={() => onOpenWeek("review")} initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }}>
                  Review minulého týdne je hotové<ChevronRight size={14} aria-hidden="true" />
                </motion.button>
              )}
            </AnimatePresence>
          </div>
        )}

        <section className="hero" aria-label="Dnešní bílkoviny a kalorie">
          <h1 className="gt">{hero}</h1>
          <div className="protein">
            <p className="protein__value" id="protein-value">
              <strong><RollingNumber value={totals.protein} delay={fedPulse ? 0.45 : 0} /></strong>
              <span>/ {formatNumber(goalProtein, 0)} g bílkovin</span>
            </p>
            {/* kcal řádek je popisek baru; bar = snědené kcal z dnešního cíle (trénink a kroky ho zvednou → kapalina se odlije) */}
            <p className="kcal-line">
              <span>{formatNumber(totals.kcal, 0)} z <RollingNumber value={kcalGoal} digits={0} /> kcal</span>
              <b><RollingNumber value={Math.abs(kcalLeft)} digits={0} /> {kcalLeft >= 0 ? "zbývá" : "nad cílem"}</b>
            </p>
            <LiquidBar value={totals.kcal / Math.max(1, kcalGoal)} label={`Kalorie ${formatNumber(totals.kcal, 0)} z ${formatNumber(kcalGoal, 0)} kcal`} delayMs={fedPulse ? 450 : 0} />
            {/* týden jedním řádkem: zbytek rozpočtu a doporučení na dnešek; klepnutí otevře Týden */}
            <button type="button" className="week-line" onClick={() => onOpenWeek()}>
              <span className="week-line__text num">
                {remaining >= 0
                  ? <>Týden: zbývá <b>{formatNumber(remaining, 0)}</b> kcal · dnes doporučeno {formatNumber(recommended, 0)}</>
                  : <>Týden: <b>{formatNumber(-remaining, 0)}</b> kcal přes · drž aspoň {formatNumber(recommended, 0)}</>}
              </span>
              <MiniStrip days={days} />
            </button>
            <div className="activity" role="group" aria-label="Dnešní aktivita">
              <button type="button" className={todayActivity?.strength ? "activity__toggle is-on" : "activity__toggle"} aria-pressed={Boolean(todayActivity?.strength)} onClick={() => toggleStrength(todayKey)}
                data-glass="strength" data-glass-kind="tile" data-glass-icon={todayActivity?.strength ? "checkmark.circle.fill" : "circle"} data-glass-on={String(Boolean(todayActivity?.strength))}
                data-glass-label="Silový trénink" data-glass-sub={`+${formatNumber(strengthKcal(weight), 0)} kcal`}>
                <span className="activity__check" aria-hidden="true"><Check size={13} strokeWidth={3} /></span>
                <span>Silový trénink</span>
                <small>+{formatNumber(strengthKcal(weight), 0)} kcal</small>
              </button>
              <button type="button" className={stepsBonus > 0 ? "activity__toggle is-on" : "activity__toggle"} aria-expanded={stepsOpen} aria-controls="steps-panel" onClick={openSteps}
                data-glass="steps" data-glass-kind="tile" data-glass-icon="figure.walk" data-glass-on={String(stepsBonus > 0)}
                data-glass-label={steps > 0 ? `${formatNumber(steps, 0)} kroků` : "Kroky"} data-glass-sub={stepsBonus > 0 ? `+${formatNumber(stepsBonus, 0)} kcal` : steps > 0 ? "pod 1 000 nic navíc" : "zapiš dnešní"}>
                <span className="activity__check activity__check--steps" aria-hidden="true"><Footprints size={13} strokeWidth={2.4} /></span>
                <span className="num">{steps > 0 ? `${formatNumber(steps, 0)} kroků` : "Kroky"}</span>
                <small>{stepsBonus > 0 ? `+${formatNumber(stepsBonus, 0)} kcal` : steps > 0 ? "pod 1 000 nic navíc" : "zapiš dnešní"}</small>
              </button>
            </div>
            <div id="steps-panel" className={stepsOpen ? "steps-panel is-open" : "steps-panel"} {...(stepsOpen ? {} : { inert: "" })}>
              <div>
                <div className="steps-panel__inner">
                  <p className="steps-panel__value num"><strong>{formatNumber(steps, 0)}</strong><span>kroků{stepsBonus > 0 ? ` · +${formatNumber(stepsBonus, 0)} kcal` : ""}</span></p>
                  <GlassSlider value={Math.min(STEPS_MAX, steps)} min={0} max={STEPS_MAX} step={500} label="Dnešní kroky" onChange={(value) => setSteps(todayKey, value)} />
                  <div className="steps-panel__presets">
                    {STEP_PRESETS.map((preset) => (
                      <button key={preset} type="button" className={steps === preset ? "chip is-active" : "chip"} aria-pressed={steps === preset} onClick={() => setSteps(todayKey, preset)}>{formatNumber(preset / 1000, 0)}k</button>
                    ))}
                    <button type="button" className="chip chip--done" onClick={() => setStepsOpen(false)}>Hotovo</button>
                  </div>
                </div>
              </div>
            </div>
          </div>
        </section>

        <section className="zone" aria-labelledby="today-title">
          <h2 className="zone-title" id="today-title">Dnes {dayMeals.length > 0 && <small>{dayMeals.length}</small>}</h2>
          {nativeLists && dayMeals.length > 0
            ? <div className="native-list" data-native-list="today" style={{ height: dayMeals.length * NATIVE_ROW_HEIGHT }} />
            : (
              <div className="rows">
                {dayMeals.length
                  ? dayMeals.map((meal) => <MealCard key={meal.id} meal={meal} onClick={() => onOpenMeal(meal)} />)
                  : <p className="quiet">Zatím nic zapsaného.</p>}
              </div>
            )}
        </section>

        {quick.length > 0 && (
          <section className="zone" aria-labelledby="quick-title">
            <h2 className="zone-title" id="quick-title">Rychle zapsat</h2>
            {nativeLists ? <div className="native-list" data-native-list="quick" style={{ height: quick.length * NATIVE_ROW_HEIGHT }} /> : (
            <div className="rows">
              {quick.map((source) => {
                const isOpen = openQuick === source.key;
                const amount = amountOf(source);
                const preview = macrosFor(source, amount);
                return (
                  <div key={source.key} className={isOpen ? "quick is-open" : "quick"}>
                    <div className="quick__row">
                      <button type="button" className="quick__main" aria-expanded={isOpen} onClick={() => (isNative() ? openNativeQuick(source) : setOpenQuick(isOpen ? null : source.key))}>
                        <strong>{source.name}</strong>
                        <small>{amountLabel(source, amount)}, {formatNumber(preview.protein)} g bílkovin, {formatNumber(preview.kcal, 0)} kcal</small>
                      </button>
                      <button type="button" className="quick__add" data-glass={`add-${source.key}`} data-glass-kind="circle" data-glass-icon="plus" aria-label={`Zapsat ${source.name}, ${amountLabel(source, amount)}`} onClick={() => logQuick(source)}>
                        <Plus size={19} />
                      </button>
                    </div>
                    <div className="quick__panel" {...(isOpen ? {} : { inert: "" })}>
                      <div>
                        <div className="quick__panel-inner">
                          <GramPicker source={source} amount={amount} onChange={(value) => setAmounts((current) => ({ ...current, [source.key]: value }))} />
                          <button type="button" className="button-primary" onClick={() => logQuick(source)}>Zapsat {amountLabel(source, amount)}</button>
                        </div>
                      </div>
                    </div>
                  </div>
                );
              })}
            </div>
            )}
          </section>
        )}

        <nav className="destinations" aria-label="Další">
          <button type="button" className="button-secondary" onClick={() => onOpenWeek()}><CalendarDays size={18} aria-hidden />Týden</button>
          <button type="button" className="button-secondary" onClick={onOpenFoods}><UtensilsCrossed size={18} aria-hidden />Moje jídla</button>
        </nav>
        <button type="button" className="goal-link" onClick={openGoals}>
          <SlidersHorizontal size={15} aria-hidden="true" />
          Denní cíl {formatNumber(settings.goals.kcal, 0)} kcal
        </button>
      </div>
      <GoalsSheet open={goalOpen} onClose={() => setGoalOpen(false)} />
      <WeightSheet open={weightOpen} onClose={() => setWeightOpen(false)} onSaved={weighed} />
      <UndoToast notice={notice} onUndo={undo} />

      <MascotDock mood={mood} hidden={composerOpen} onOpen={onAddFood} fedPulse={fedPulse} eyeTarget={mood === "progress" && !intro ? "#protein-value" : undefined} intro={intro} onIntroDone={onIntroDone} morph={morph} />
    </main>
  );
}
