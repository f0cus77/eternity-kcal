import { useState } from "react";
import { motion } from "framer-motion";
import { ArrowLeft, Plus, Search, Trash2 } from "lucide-react";

import GramPicker, { amountLabel } from "@/components/GramPicker";
import { isNative, nativeGrams, nativeNewFood } from "@/lib/native";
import Page from "@/components/Page";
import Sheet from "@/components/Sheet";
import { dateKey, formatNumber } from "@/lib/format";
import { generateId } from "@/lib/generate-id";
import { itemFrom, macrosFor, mealFromItems, sourceFromFood } from "@/lib/portion";
import type { CustomFood, MealEntry } from "@/types/nutrition";

interface Props {
  open: boolean;
  onExited: () => void;
  customFoods: CustomFood[];
  addCustomFood: (food: CustomFood) => void;
  removeCustomFood: (id: string) => void;
  updateCustomFood: (food: CustomFood) => void;
  onSaveMeal: (meal: MealEntry) => void | Promise<void>;
  onClose: () => void;
}

type Draft = { name: string; unit: "grams" | "serving"; servingGrams: string; protein: string; kcal: string; carbs: string; fat: string };
const EMPTY_DRAFT: Draft = { name: "", unit: "grams", servingGrams: "", protein: "", kcal: "", carbs: "", fat: "" };
const num = (value: string) => Number(value.replace(",", ".")) || 0;

export default function CustomFoodsPage({ open, onExited, customFoods, addCustomFood, removeCustomFood, updateCustomFood, onSaveMeal, onClose }: Props) {
  const [query, setQuery] = useState("");
  const [openId, setOpenId] = useState<string | null>(null);
  const [amounts, setAmounts] = useState<Record<string, number>>({});
  const [confirmDelete, setConfirmDelete] = useState<string | null>(null);
  const [draft, setDraft] = useState<Draft | null>(null);
  const [logged, setLogged] = useState<string | null>(null);
  const [renaming, setRenaming] = useState<{ food: CustomFood; name: string } | null>(null);
  const renamed = renaming?.name.trim() ?? "";
  const canRename = renaming !== null && renamed.length > 0 && renamed !== renaming.food.name;
  const saveRename = () => {
    if (!renaming || !canRename) return;
    updateCustomFood({ ...renaming.food, name: renamed });
    setRenaming(null);
  };

  const needle = query.trim().toLocaleLowerCase("cs-CZ");
  const visible = customFoods.filter((food) => food.name.toLocaleLowerCase("cs-CZ").includes(needle));

  const remove = (id: string) => {
    if (confirmDelete !== id) {
      setConfirmDelete(id);
      window.setTimeout(() => setConfirmDelete((current) => (current === id ? null : current)), 3500);
      return;
    }
    removeCustomFood(id);
    setConfirmDelete(null);
  };

  // iOS: nativní okno (Liquid Glass), ukládá se stejně jako webový formulář
  const openNewFood = async () => {
    if (!isNative()) return setDraft({ ...EMPTY_DRAFT });
    const food = await nativeNewFood();
    if (food === "unsupported") return setDraft({ ...EMPTY_DRAFT });
    if (!food) return;
    const isServing = food.unit === "serving";
    addCustomFood({
      id: generateId(),
      name: food.name,
      unit: food.unit,
      servingGrams: isServing ? food.servingGrams || undefined : 100,
      maxServings: isServing ? 4 : undefined,
      macrosPerServing: { protein: food.protein, kcal: Math.round(food.kcal), carbs: food.carbs, fat: food.fat, fibre: 0, sugar: 0 },
    });
  };

  const saveDraft = () => {
    if (!draft || !draft.name.trim()) return;
    const isServing = draft.unit === "serving";
    addCustomFood({
      id: generateId(),
      name: draft.name.trim(),
      unit: draft.unit,
      servingGrams: isServing ? num(draft.servingGrams) || undefined : 100,
      maxServings: isServing ? 4 : undefined,
      macrosPerServing: { protein: num(draft.protein), kcal: Math.round(num(draft.kcal)), carbs: num(draft.carbs), fat: num(draft.fat), fibre: 0, sugar: 0 },
    });
    setDraft(null);
  };

  return (
    <Page open={open} label="Moje jídla" onExited={onExited}>
      <div className="page__inner">
        <header className="page-header">
          <button type="button" className="icon-button" onClick={onClose} aria-label="Zpět"><ArrowLeft size={19} /></button>
          <h1><span className="gt">Moje jídla</span></h1>
          <button type="button" className="icon-button" onClick={openNewFood} aria-label="Nové jídlo"><Plus size={20} /></button>
        </header>

        {customFoods.length > 5 && (
          <label className="search">
            <Search size={18} />
            <input value={query} onChange={(event) => setQuery(event.target.value)} placeholder="Hledat" aria-label="Hledat v mých jídlech" />
          </label>
        )}

        {visible.length > 0 ? (
          <div className="rows">
            {visible.map((food) => {
              const source = sourceFromFood(food);
              const amount = amounts[source.key] ?? source.defaultAmount;
              const preview = macrosFor(source, amount);
              const isOpen = openId === food.id;
              return (
                <div key={food.id} className={isOpen ? "quick is-open" : "quick"}>
                  <div className="quick__row">
                    <button
                      type="button"
                      className="quick__main"
                      aria-expanded={isOpen}
                      onClick={async () => {
                        if (!isNative()) return setOpenId(isOpen ? null : food.id);
                        const result = await nativeGrams(source, amount, "Zapsat dnes");
                        if (!result) return;
                        setAmounts((current) => ({ ...current, [source.key]: result.amount }));
                        if (result.log) {
                          await onSaveMeal(mealFromItems([itemFrom(source, result.amount)], dateKey(new Date()), "Z uložených jídel"));
                          setLogged(food.id);
                          window.setTimeout(() => setLogged(null), 2200);
                        }
                      }}
                    >
                      <strong>{source.name}</strong>
                      <small>{amountLabel(source, amount)}, {formatNumber(preview.protein)} g bílkovin, {formatNumber(preview.kcal, 0)} kcal</small>
                    </button>
                    {!food.locked && (
                      <button type="button" className={confirmDelete === food.id ? "chip is-active" : "icon-button"} onClick={() => remove(food.id)} aria-label={`Smazat ${source.name}`} style={{ border: confirmDelete === food.id ? undefined : 0, color: "var(--muted)" }}>
                        {confirmDelete === food.id ? "Smazat?" : <Trash2 size={16} />}
                      </button>
                    )}
                  </div>
                  <div className="quick__panel" {...(isOpen ? {} : { inert: "" })}>
                    <div>
                      <div className="quick__panel-inner">
                        <GramPicker source={source} amount={amount} onChange={(value) => setAmounts((current) => ({ ...current, [source.key]: value }))} />
                        <button
                          type="button"
                          className="button-primary"
                          onClick={async () => {
                            await onSaveMeal(mealFromItems([itemFrom(source, amount)], dateKey(new Date()), "Z uložených jídel"));
                            setLogged(food.id);
                            window.setTimeout(() => setLogged(null), 2200);
                          }}
                        >
                          {logged === food.id ? "Zapsáno. Maličkost." : `Zapsat dnes ${amountLabel(source, amount)}`}
                        </button>
                        <button type="button" className="text-button text-button--muted quick__rename" onClick={() => setRenaming({ food, name: food.name })}>Přejmenovat</button>
                      </div>
                    </div>
                  </div>
                </div>
              );
            })}
          </div>
        ) : (
          <p className="quiet" style={{ borderTop: "1px solid var(--line)" }}>{customFoods.length ? "Nic takového tu není." : "Zatím nic uloženého. Přidej jídlo přes + nebo ho ulož z detailu zapsaného jídla."}</p>
        )}
      </div>

      <Sheet open={renaming !== null} onClose={() => setRenaming(null)} title="Přejmenovat" label="Přejmenovat jídlo">
        {renaming && (
          <form onSubmit={(event) => { event.preventDefault(); saveRename(); }}>
            <div className="field-row">
              <span>Název</span>
              <label style={{ flex: 1 }}>
                <input type="text" value={renaming.name} onChange={(event) => setRenaming({ ...renaming, name: event.target.value })} aria-label="Nový název" enterKeyHint="done" maxLength={60} />
              </label>
            </div>
            <div className="sheet-actions"><button type="submit" className="button-primary" disabled={!canRename}>Uložit</button></div>
          </form>
        )}
      </Sheet>

      <Sheet open={draft !== null} onClose={() => setDraft(null)} title="Nové jídlo" label="Nové jídlo">
        {draft && (
          <>
            <div className="field-row">
              <span>Název</span>
              <label style={{ flex: 1 }}><input type="text" value={draft.name} onChange={(event) => setDraft({ ...draft, name: event.target.value })} aria-label="Název" /></label>
            </div>
            <div className="segmented" role="tablist" aria-label="Hodnoty platí" style={{ gridTemplateColumns: "1fr 1fr", margin: "16px 0 6px" }}>
              {(["grams", "serving"] as const).map((unit) => (
                <button key={unit} type="button" role="tab" aria-selected={draft.unit === unit} onClick={() => setDraft({ ...draft, unit })}>
                  {draft.unit === unit && <motion.span layoutId="unit-pill" className="seg-pill" transition={{ type: "spring", stiffness: 520, damping: 40 }} />}
                  <span>{unit === "grams" ? "Na 100 g" : "Na porci"}</span>
                </button>
              ))}
            </div>
            {draft.unit === "serving" && <DraftField label="Porce váží" value={draft.servingGrams} unit="g" onChange={(servingGrams) => setDraft({ ...draft, servingGrams })} />}
            <DraftField label="Bílkoviny" value={draft.protein} unit="g" onChange={(protein) => setDraft({ ...draft, protein })} />
            <DraftField label="Kalorie" value={draft.kcal} unit="kcal" onChange={(kcal) => setDraft({ ...draft, kcal })} />
            <DraftField label="Sacharidy" value={draft.carbs} unit="g" onChange={(carbs) => setDraft({ ...draft, carbs })} />
            <DraftField label="Tuky" value={draft.fat} unit="g" onChange={(fat) => setDraft({ ...draft, fat })} />
            <div className="sheet-actions"><button type="button" className="button-primary" onClick={saveDraft} disabled={!draft.name.trim()}>Uložit jídlo</button></div>
          </>
        )}
      </Sheet>
    </Page>
  );
}

function DraftField({ label, value, onChange, unit }: { label: string; value: string; onChange: (value: string) => void; unit: string }) {
  return (
    <div className="field-row">
      <span>{label}</span>
      <label>
        <input type="number" inputMode="decimal" value={value} onChange={(event) => onChange(event.target.value)} aria-label={label} placeholder="0" />
        <small>{unit}</small>
      </label>
    </div>
  );
}
