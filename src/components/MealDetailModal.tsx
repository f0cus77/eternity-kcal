import { useEffect, useMemo, useState } from "react";

import GramPicker, { amountLabel } from "@/components/GramPicker";
import { mealName } from "@/components/MealCard";
import Sheet from "@/components/Sheet";
import { dateKey, formatNumber } from "@/lib/format";
import { generateId } from "@/lib/generate-id";
import { itemFrom, macrosFor, sourceFromItem, sumMacros, type PortionSource } from "@/lib/portion";
import type { CustomFood, MealEntry } from "@/types/nutrition";

interface MealDetailModalProps {
  meal: MealEntry | null;
  onClose: () => void;
  onRemoveMeal: (id: string) => void | Promise<void>;
  onUpdateMeal: (meal: MealEntry) => void | Promise<void>;
  onSaveAsCustomFood: (food: CustomFood) => void | Promise<void>;
  onCopyToToday: (meal: MealEntry) => void | Promise<void>;
}

type Line = { id: string; source: PortionSource; amount: number; original: number };

export default function MealDetailModal({ meal, onClose, onRemoveMeal, onUpdateMeal, onSaveAsCustomFood, onCopyToToday }: MealDetailModalProps) {
  const [shown, setShown] = useState<MealEntry | null>(meal);
  const [lines, setLines] = useState<Line[]>([]);
  const [openLine, setOpenLine] = useState<string | null>(null);
  const [saveName, setSaveName] = useState<string | null>(null);
  const [confirmDelete, setConfirmDelete] = useState(false);
  const [savedFood, setSavedFood] = useState(false);

  // drží obsah i během zavírací animace
  useEffect(() => {
    if (!meal) return;
    setShown(meal);
    setLines(meal.items.map((item) => {
      const source = sourceFromItem(item);
      return { id: item.id, source, amount: source.defaultAmount, original: source.defaultAmount };
    }));
    setOpenLine(null);
    setSaveName(null);
    setConfirmDelete(false);
    setSavedFood(false);
  }, [meal]);

  const total = useMemo(() => sumMacros(lines.map((line) => macrosFor(line.source, line.amount))), [lines]);
  const dirty = lines.some((line) => line.amount !== line.original);
  const isToday = shown?.date === dateKey(new Date());

  const saveEdits = async () => {
    if (!shown) return;
    const items = lines.map((line) => ({ ...itemFrom(line.source, line.amount), id: line.id }));
    await onUpdateMeal({ ...shown, items, total: sumMacros(items) });
    onClose();
  };

  const saveAsFood = async () => {
    if (!shown || !saveName?.trim()) return;
    const grams = lines.reduce((sum, line) => sum + (line.source.unit === "grams" && line.source.measure !== "ml" ? line.amount : 0), 0);
    await onSaveAsCustomFood({
      id: generateId(),
      name: saveName.trim(),
      macrosPerServing: total,
      unit: grams > 0 ? "grams" : "serving",
      servingGrams: grams > 0 ? Math.round(grams) : undefined,
      maxServings: grams > 0 ? undefined : 4,
    });
    setSaveName(null);
    setSavedFood(true);
  };

  const remove = async () => {
    if (!shown) return;
    if (!confirmDelete) {
      setConfirmDelete(true);
      window.setTimeout(() => setConfirmDelete(false), 3500);
      return;
    }
    await onRemoveMeal(shown.id);
    onClose();
  };

  return (
    <Sheet open={Boolean(meal)} onClose={onClose} title={shown ? mealName(shown) : ""} label="Detail jídla">
      {shown && (
        <>
          <div className="detail-sum">
            <p><strong>{formatNumber(total.protein)}</strong><span>g bílkovin</span></p>
            <small>
              {formatNumber(total.kcal, 0)} kcal, sacharidy {formatNumber(total.carbs)} g{total.fat > 0 ? `, tuky ${formatNumber(total.fat)} g` : ""}
              <br />
              {new Date(shown.timestamp).toLocaleString("cs-CZ", { weekday: "long", day: "numeric", month: "long", hour: "2-digit", minute: "2-digit" })}
            </small>
          </div>

          {lines.map((line, index) => {
            const isOpen = openLine === line.id;
            const macros = macrosFor(line.source, line.amount);
            return (
              <div key={line.id} className="detail-item">
                <button type="button" aria-expanded={isOpen} onClick={() => setOpenLine(isOpen ? null : line.id)}>
                  <span>
                    <strong>{line.source.name}</strong>
                    <small>{formatNumber(macros.protein)} g bílkovin, {formatNumber(macros.kcal, 0)} kcal</small>
                  </span>
                  <span className={isOpen ? "chip is-active" : "chip"} style={{ display: "inline-flex", alignItems: "center" }}>{amountLabel(line.source, line.amount)}</span>
                </button>
                {isOpen && (
                  <GramPicker source={line.source} amount={line.amount} onChange={(amount) => setLines((current) => current.map((value, i) => (i === index ? { ...value, amount } : value)))} />
                )}
              </div>
            );
          })}

          {saveName !== null && (
            <div className="save-food">
              <input value={saveName} onChange={(event) => setSaveName(event.target.value)} onKeyDown={(event) => { if (event.key === "Enter") saveAsFood(); }} aria-label="Název uloženého jídla" autoFocus />
              <button type="button" className="button-primary" style={{ minHeight: 44 }} onClick={saveAsFood} disabled={!saveName.trim()}>Uložit</button>
            </div>
          )}

          <div className="sheet-actions">
            {dirty && <button type="button" className="button-primary" onClick={saveEdits}>Uložit změny</button>}
            {!isToday && <button type="button" className={dirty ? "button-secondary" : "button-primary"} onClick={async () => { await onCopyToToday(shown); onClose(); }}>Zapsat znovu dnes</button>}
            <div style={{ display: "flex", flexWrap: "wrap", gap: "0 22px", marginTop: 6 }}>
              {saveName === null && (
                <button type="button" className="text-button" onClick={() => setSaveName(mealName(shown))} disabled={savedFood}>
                  {savedFood ? "Uloženo v Mých jídlech" : "Uložit do Mých jídel"}
                </button>
              )}
              <button type="button" className="text-button text-button--muted" onClick={remove}>{confirmDelete ? "Klepni znovu pro smazání" : "Smazat jídlo"}</button>
            </div>
          </div>
        </>
      )}
    </Sheet>
  );
}
