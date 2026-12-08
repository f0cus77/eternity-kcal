import { useMemo, useRef, useState } from "react";
import { AnimatePresence, motion } from "framer-motion";
import { Check, Plus, SlidersHorizontal, Undo2 } from "lucide-react";

import GoalSheet from "@/components/GoalSheet";
import GramPicker, { amountLabel } from "@/components/GramPicker";
import LiquidBar from "@/components/LiquidBar";
import { MascotDock, type MascotState } from "@/components/Mascot";
import MealCard from "@/components/MealCard";
import RollingNumber from "@/components/RollingNumber";
import ThemeToggle from "@/components/ThemeToggle";
import type { Theme } from "@/hooks/useTheme";
import { useUserSettings } from "@/hooks/useUserSettings";
import { activityBonus, activityKcal, type ActivityKind } from "@/lib/activity";
import { dateKey, formatNumber } from "@/lib/format";
import { itemFrom, macrosFor, mealFromItems, quickSources, sumMacros, type PortionSource } from "@/lib/portion";
import { currentWeight } from "@/lib/profile-storage";
import { useNutritionStore } from "@/store/useNutritionStore";
import { pickTreat } from "@/lib/treats";
import type { CustomFood, MealEntry } from "@/types/nutrition";

const ACTIVITIES: { kind: ActivityKind; label: string }[] = [
  { kind: "strength", label: "Silový trénink" },
  { kind: "steps", label: "10 000 kroků" },
];

interface IndexProps {
  meals: MealEntry[];
  customFoods: CustomFood[];
  onSaveMeal: (meal: MealEntry) => void | Promise<void>;
  removeMeal: (id: string) => void;
  onOpenMeal: (meal: MealEntry) => void;
  onAddFood: () => void;
  onOpenHistory: () => void;
  onOpenFoods: () => void;
  composerOpen: boolean;
  intro: boolean;
  onIntroDone: () => void;
  /** maskot se právě mění v okno (nebo okno zpět v maskota) */
  morph: boolean;
  fedPulse: number;
  theme: Theme;
  onToggleTheme: () => void;
}

export default function Index({ meals, customFoods, onSaveMeal, removeMeal, onOpenMeal, onAddFood, onOpenHistory, onOpenFoods, composerOpen, intro, onIntroDone, morph, fedPulse, theme, onToggleTheme }: IndexProps) {
  const { settings } = useUserSettings();
  const [openQuick, setOpenQuick] = useState<string | null>(null);
  const [amounts, setAmounts] = useState<Record<string, number>>({});
  const [notice, setNotice] = useState<{ text: string; id: string } | null>(null);
  const noticeTimer = useRef(0);
  const [goalOpen, setGoalOpen] = useState(false);
  // náhodné oblíbené jídlo pro hero; po každém zápisu (fedPulse) se vylosuje další
  const [treatSeed] = useState(() => Math.floor(Math.random() * 1000));

  const now = new Date();
  const todayKey = dateKey(now);
  const todayActivity = useNutritionStore((state) => state.activity[todayKey]);
  const toggleActivity = useNutritionStore((state) => state.toggleActivity);
  // váha se mění jen v Historii; po zavření stránky se Index znovu vykreslí
  const weight = currentWeight();
  const dayMeals = useMemo(() => meals.filter((meal) => meal.date === todayKey).sort((a, b) => b.timestamp - a.timestamp), [meals, todayKey]);
  const totals = useMemo(() => sumMacros(dayMeals.map((meal) => meal.total)), [dayMeals]);
  const quick = useMemo(() => quickSources(meals, customFoods), [meals, customFoods]);

  const goalProtein = Math.max(1, settings.goals.protein);
  const proteinDone = totals.protein >= goalProtein;
  // dnešní cíl = běžný den + trénink a kroky, pokud jsou dnes odškrtnuté
  const kcalGoal = settings.goals.kcal + activityBonus(todayActivity, weight);
  const kcalLeft = Math.round(kcalGoal - totals.kcal);

  const mood: MascotState = proteinDone ? "success" : dayMeals.length ? "progress" : "calm";

  // zbývající kcal přepočtené na oblíbené jídlo (počty a kcal v lib/treats.ts)
  const treat = pickTreat(kcalLeft, treatSeed + fedPulse);

  const hero = treat
    ? <>Ještě můžeš zprasit <em>{treat.count}</em> {treat.label}.</>
    : <>Dnešní limit je plný.</>;

  const amountOf = (source: PortionSource) => amounts[source.key] ?? source.defaultAmount;

  const logQuick = async (source: PortionSource) => {
    const amount = amountOf(source);
    const meal = mealFromItems([itemFrom(source, amount)], todayKey);
    await onSaveMeal(meal);
    setOpenQuick(null);
    setNotice({ text: `${source.name}, ${amountLabel(source, amount)}. Zapsáno.`, id: meal.id });
    window.clearTimeout(noticeTimer.current);
    noticeTimer.current = window.setTimeout(() => setNotice(null), 4200);
  };

  const undo = () => {
    if (notice) removeMeal(notice.id);
    setNotice(null);
  };

  return (
    <main className="screen">
      <div className="screen__inner">
        <header className="today-header">
          <div>
            <p className="brand">Eternity</p>
            <p className="today-date">{now.toLocaleDateString("cs-CZ", { weekday: "long", day: "numeric", month: "long" })}</p>
          </div>
          <ThemeToggle theme={theme} onToggle={onToggleTheme} />
        </header>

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
            <div className="activity" role="group" aria-label="Dnešní aktivita">
              {ACTIVITIES.map(({ kind, label }) => {
                const on = Boolean(todayActivity?.[kind]);
                const kcal = activityKcal(kind, weight);
                return (
                  <button key={kind} type="button" className={on ? "activity__toggle is-on" : "activity__toggle"} aria-pressed={on} onClick={() => toggleActivity(todayKey, kind)}>
                    <span className="activity__check" aria-hidden="true"><Check size={13} strokeWidth={3} /></span>
                    <span>{label}</span>
                    <small>+{formatNumber(kcal, 0)} kcal</small>
                  </button>
                );
              })}
            </div>
          </div>
        </section>

        <section className="zone" aria-labelledby="today-title">
          <h2 className="zone-title gt" id="today-title">Dnes {dayMeals.length > 0 && <small>{dayMeals.length}</small>}</h2>
          <div className="rows">
            {dayMeals.length
              ? dayMeals.map((meal) => <MealCard key={meal.id} meal={meal} onClick={() => onOpenMeal(meal)} />)
              : <p className="quiet">Zatím nic zapsaného.</p>}
          </div>
        </section>

        {quick.length > 0 && (
          <section className="zone" aria-labelledby="quick-title">
            <h2 className="zone-title gt" id="quick-title">Rychle zapsat</h2>
            <div className="rows">
              {quick.map((source) => {
                const isOpen = openQuick === source.key;
                const amount = amountOf(source);
                const preview = macrosFor(source, amount);
                return (
                  <div key={source.key} className={isOpen ? "quick is-open" : "quick"}>
                    <div className="quick__row">
                      <button type="button" className="quick__main" aria-expanded={isOpen} onClick={() => setOpenQuick(isOpen ? null : source.key)}>
                        <strong>{source.name}</strong>
                        <small>{amountLabel(source, amount)}, {formatNumber(preview.protein)} g bílkovin, {formatNumber(preview.kcal, 0)} kcal</small>
                      </button>
                      <button type="button" className="quick__add" aria-label={`Zapsat ${source.name}, ${amountLabel(source, amount)}`} onClick={() => logQuick(source)}>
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
          </section>
        )}

        <nav className="destinations" aria-label="Další">
          <button type="button" className="button-secondary" onClick={onOpenHistory}>Historie</button>
          <button type="button" className="button-secondary" onClick={onOpenFoods}>Moje jídla</button>
        </nav>
        <button type="button" className="goal-link" onClick={() => setGoalOpen(true)}>
          <SlidersHorizontal size={15} aria-hidden="true" />
          Denní cíl {formatNumber(settings.goals.kcal, 0)} kcal
        </button>
      </div>
      <GoalSheet open={goalOpen} onClose={() => setGoalOpen(false)} />

      <div className="toast-anchor" aria-live="polite">
        <AnimatePresence>
          {notice && (
            <motion.div className="toast" initial={{ opacity: 0, y: 14, scale: 0.96 }} animate={{ opacity: 1, y: 0, scale: 1 }} exit={{ opacity: 0, y: 8, scale: 0.98 }} transition={{ type: "spring", stiffness: 420, damping: 32 }}>
              <span>{notice.text}</span>
              <button type="button" onClick={undo}><Undo2 size={15} />Vrátit</button>
            </motion.div>
          )}
        </AnimatePresence>
      </div>

      <MascotDock mood={mood} hidden={composerOpen} onOpen={onAddFood} fedPulse={fedPulse} eyeTarget={mood === "progress" && !intro ? "#protein-value" : undefined} intro={intro} onIntroDone={onIntroDone} morph={morph} />
    </main>
  );
}
