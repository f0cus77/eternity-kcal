import { useCallback, useEffect, useRef, useState } from "react";
import { AnimatePresence } from "framer-motion";

import AddFoodModal from "@/components/AddFoodModal";
import { MascotIntro } from "@/components/Mascot";
import MealDetailModal from "@/components/MealDetailModal";
import UpdatePrompt from "@/components/UpdatePrompt";
import { hasNativeMascot, isNative, nativeCompose, nativeMealDetail, onQuickLog, setGlassVisible, startNativeAnalysis, startNativeGlass } from "@/lib/native";
import { mealName } from "@/components/MealCard";
import { useTheme } from "@/hooks/useTheme";
import { dateKey } from "@/lib/format";
import { generateId } from "@/lib/generate-id";
import CustomFoods from "@/pages/CustomFoods";
import Index from "@/pages/Index";
import Week from "@/pages/Week";
import { useNutritionStore } from "@/store/useNutritionStore";
import type { MealEntry } from "@/types/nutrition";

type Overlay = "week" | "foods" | null;

const INTRO_KEY = "eternity:intro-shown";
const shouldShowIntro = () => {
  if (matchMedia("(prefers-reduced-motion: reduce)").matches) return false;
  try { return sessionStorage.getItem(INTRO_KEY) !== "1"; } catch { return false; }
};

export default function App() {
  const { theme } = useTheme();
  const [composerOpen, setComposerOpen] = useState(false);
  // okno je vidět včetně morfu zpět do maskota – po tu dobu je maskot v docku schovaný
  const [composerShown, setComposerShown] = useState(false);
  const [overlay, setOverlay] = useState<Overlay>(null);
  // stránka zůstává připojená i během zavírací animace; odpojí ji až její onExited
  const [shownOverlay, setShownOverlay] = useState<Overlay>(null);
  const overlayRef = useRef<Overlay>(null);
  overlayRef.current = overlay;
  const openOverlay = (next: Exclude<Overlay, null>) => { setOverlay(next); setShownOverlay(next); };
  // znovu otevřená během zavírání → nechat připojenou
  const pageExited = useCallback(() => setShownOverlay((current) => (overlayRef.current === current ? current : null)), []);
  const [weekFocus, setWeekFocus] = useState<"review" | undefined>(undefined);
  const [selectedMeal, setSelectedMeal] = useState<MealEntry | null>(null);
  const [fedPulse, setFedPulse] = useState(0);
  const [intro, setIntro] = useState(shouldShowIntro);

  const meals = useNutritionStore((state) => state.meals);
  const customFoods = useNutritionStore((state) => state.customFoods);
  const addMeal = useNutritionStore((state) => state.addMeal);
  const removeMeal = useNutritionStore((state) => state.removeMeal);
  const addCustomFood = useNutritionStore((state) => state.addCustomFood);
  const removeCustomFood = useNutritionStore((state) => state.removeCustomFood);
  const updateCustomFood = useNutritionStore((state) => state.updateCustomFood);

  const saveMeal = useCallback((meal: MealEntry) => {
    const isNew = !useNutritionStore.getState().meals.some((entry) => entry.id === meal.id);
    addMeal(meal);
    if (isNew && meal.date === dateKey(new Date())) setFedPulse((value) => value + 1);
  }, [addMeal]);

  const copyToToday = useCallback((meal: MealEntry) => {
    saveMeal({ ...meal, id: generateId(), date: dateKey(new Date()), timestamp: Date.now(), items: meal.items.map((item) => ({ ...item, id: generateId() })) });
  }, [saveMeal]);

  const finishIntro = useCallback(() => {
    try { sessionStorage.setItem(INTRO_KEY, "1"); } catch { /* nevadí */ }
    setIntro(false);
  }, []);

  // pojistka: kdyby se úvodní animace zastavila (appka na pozadí), nesmí úvod zůstat viset
  useEffect(() => {
    if (!intro) return;
    const timer = window.setTimeout(finishIntro, 3000);
    return () => window.clearTimeout(timer);
  }, [intro, finishIntro]);

  // iOS appka: nativní sklo nad tlačítky Dnes – schované, když je otevřená stránka nebo okno
  const glassHidden = intro || composerShown || overlay !== null || selectedMeal !== null;
  useEffect(() => startNativeGlass(), []);
  useEffect(() => startNativeAnalysis(), []);
  // widget Rychle zapsat / připomínka: rovnou nativní zápis (text, foťák na jídlo, foťák na etiketu)
  useEffect(() => onQuickLog((mode) => {
    setOverlay(null);
    setSelectedMeal(null);
    nativeCompose(useNutritionStore.getState().customFoods, saveMeal, mode);
  }), [saveMeal]);
  const openMeal = (meal: MealEntry) => {
    if (!isNative()) return setSelectedMeal(meal);
    nativeMealDetail(meal, { update: addMeal, remove: removeMeal, saveFood: addCustomFood, copy: copyToToday }, mealName(meal));
  };
  useEffect(() => { setGlassVisible(!glassHidden); }, [glassHidden, theme]);

  return (
    <>
      <Index
        meals={meals}
        customFoods={customFoods}
        onSaveMeal={saveMeal}
        removeMeal={removeMeal}
        onOpenMeal={(meal) => { if (!composerOpen) openMeal(meal); }}
        onAddFood={() => {
          // iOS appka: nativní okno Zapsat jídlo (skutečné Liquid Glass), web dál počítá a ukládá
          if (isNative()) { nativeCompose(customFoods, saveMeal); return; }
          if (!selectedMeal && !composerShown) { setComposerShown(true); setComposerOpen(true); }
        }}
        onOpenWeek={(focus) => { setWeekFocus(focus); openOverlay("week"); }}
        onOpenFoods={() => openOverlay("foods")}
        composerOpen={composerShown || overlay !== null || selectedMeal !== null}
        morph={composerShown}
        intro={intro}
        onIntroDone={finishIntro}
        fedPulse={fedPulse}
        theme={theme}
      />

      {shownOverlay === "week" && <Week open={overlay === "week"} focus={weekFocus} onExited={pageExited} meals={meals} onClose={() => setOverlay(null)} onOpenMeal={openMeal} />}
      {shownOverlay === "foods" && <CustomFoods open={overlay === "foods"} onExited={pageExited} customFoods={customFoods} addCustomFood={addCustomFood} removeCustomFood={removeCustomFood} updateCustomFood={updateCustomFood} onSaveMeal={saveMeal} onClose={() => setOverlay(null)} />}

      <AddFoodModal open={composerOpen} onClose={() => setComposerOpen(false)} onAddMeal={saveMeal} customFoods={customFoods} onExited={() => setComposerShown(false)} />

      <MealDetailModal
        meal={selectedMeal}
        onClose={() => setSelectedMeal(null)}
        onRemoveMeal={removeMeal}
        onUpdateMeal={addMeal}
        onSaveAsCustomFood={addCustomFood}
        onCopyToToday={copyToToday}
      />

      {/* iOS appka s nativním maskotem má vlastní úvod (maskot na krytu, pak dopluje do docku) */}
      <AnimatePresence>{intro && !hasNativeMascot() && <MascotIntro key="intro" />}</AnimatePresence>

      <UpdatePrompt />
    </>
  );
}
