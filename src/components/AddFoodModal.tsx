import { useEffect, useRef, useState } from "react";
import { motion } from "framer-motion";
import { Camera, ChevronRight, ImagePlus, ScanText, X } from "lucide-react";

import GramPicker, { amountLabel } from "@/components/GramPicker";
import Mascot from "@/components/Mascot";
import Sheet from "@/components/Sheet";
import { dateKey, formatNumber } from "@/lib/format";
import { generateId } from "@/lib/generate-id";
import { itemFrom, macrosFor, mealFromItems, sourceFromFood, sumMacros, type PortionSource } from "@/lib/portion";
import { analyzeFood, analyzeFoodPhoto, OfflineError, warmUpAnalysis, type AnalyzedFoodItem } from "@/services/api";
import type { CustomFood, FoodItem, MealEntry } from "@/types/nutrition";

interface AddFoodModalProps {
  open: boolean;
  onClose: () => void;
  onAddMeal: (meal: MealEntry) => void | Promise<void>;
  customFoods: CustomFood[];
  /** okno dotékalo zpátky do maskota a zmizelo */
  onExited?: () => void;
}

type Tab = "text" | "photo" | "saved";
type Request = { kind: "text"; text: string } | { kind: "photo"; file: File; mode: "food" | "label" };
type Draft = { source: PortionSource; amount: number };
type Manual = { name: string; grams: string; unit: "g" | "ml"; protein: string; kcal: string };

const TABS: Array<[Tab, string]> = [["text", "Text"], ["photo", "Foto"], ["saved", "Uložená"]];
const EMPTY_MANUAL: Manual = { name: "", grams: "", unit: "g", protein: "", kcal: "" };
const fade = { initial: { opacity: 0 }, animate: { opacity: 1 }, transition: { duration: 0.16 } };

export default function AddFoodModal({ open, onClose, onAddMeal, customFoods, onExited }: AddFoodModalProps) {
  const [tab, setTab] = useState<Tab>("text");
  const [text, setText] = useState("");
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<{ message: string; offline: boolean } | null>(null);
  const [comment, setComment] = useState("");
  const [drafts, setDrafts] = useState<Draft[]>([]);
  const [manual, setManual] = useState<Manual | null>(null);
  const [savedOpen, setSavedOpen] = useState<string | null>(null);
  const [savedAmounts, setSavedAmounts] = useState<Record<string, number>>({});
  const lastRequest = useRef<Request | null>(null);
  const requestId = useRef(0);
  const today = dateKey(new Date());

  const resetResult = () => {
    requestId.current += 1; // rozběhnutá analýza už nic nepřepíše
    setLoading(false);
    setError(null);
    setComment("");
    setDrafts([]);
    setManual(null);
  };

  const reset = () => {
    resetResult();
    setText("");
    setTab("text");
    setSavedOpen(null);
    setSavedAmounts({});
  };

  // zahřát serverovou funkci hned při otevření okna – než uživatel dopíše, je připravená
  useEffect(() => { if (open) warmUpAnalysis(); }, [open]);

  const toDraft = (item: AnalyzedFoodItem): Draft => ({
    source: { key: item.id, name: item.name, unit: "grams", ...(item.unit === "ml" ? { measure: "ml" as const } : {}), baseGrams: 100, per: item.per100g, defaultAmount: item.amount },
    amount: item.amount,
  });

  const run = async (request: Request) => {
    lastRequest.current = request;
    const id = ++requestId.current;
    setLoading(true);
    setError(null);
    setComment("");
    setDrafts([]);
    try {
      // výsledek se ukáže najednou, až je celý – jeden plynulý přechod místo postupného doskakování
      const result = request.kind === "text" ? await analyzeFood(request.text) : await analyzeFoodPhoto(request.file, request.mode);
      if (requestId.current !== id) return;
      setDrafts(result.items.map(toDraft));
      setComment(result.comment);
    } catch (reason) {
      if (requestId.current !== id) return;
      setDrafts([]);
      setError({
        message: reason instanceof Error ? reason.message : "Analýza se nepovedla.",
        offline: reason instanceof OfflineError,
      });
    } finally {
      if (requestId.current === id) setLoading(false);
    }
  };

  const save = async (items: FoodItem[], note = "") => {
    if (!items.length) return;
    await onAddMeal(mealFromItems(items, today, note));
    onClose();
  };

  const saveDrafts = () => save(drafts.map((draft) => itemFrom(draft.source, draft.amount)), comment);

  const saveManual = () => {
    if (!manual) return;
    const quantity = Number(manual.grams.replace(",", ".")) || undefined;
    const item: FoodItem = {
      id: generateId(),
      name: manual.name.trim() || "Jídlo",
      ...(manual.unit === "ml" ? { ml: quantity } : { grams: quantity }),
      kcal: Math.round(Number(manual.kcal.replace(",", ".")) || 0),
      protein: Math.round((Number(manual.protein.replace(",", ".")) || 0) * 10) / 10,
      carbs: 0, fat: 0, fibre: 0, sugar: 0,
    };
    save([item], "Zapsáno ručně");
  };

  const switchTab = (next: Tab) => {
    if (next === tab) return;
    resetResult();
    setTab(next);
  };

  const showResult = !loading && !error && (drafts.length > 0 || manual);
  const draftTotal = sumMacros(drafts.map((draft) => macrosFor(draft.source, draft.amount)));
  const pane = loading ? "loading" : error ? "error" : showResult ? "result" : tab;

  return (
    <Sheet open={open} onClose={onClose} onExitComplete={() => { reset(); onExited?.(); }} origin="mascot" tall title="Zapsat jídlo" label="Zapsat jídlo">
      <div className="segmented" role="tablist" aria-label="Způsob zápisu">
        {TABS.map(([key, label]) => (
          <button key={key} type="button" role="tab" aria-selected={tab === key} onClick={() => switchTab(key)}>
            {tab === key && <motion.span layoutId="seg-pill" className="seg-pill" transition={{ type: "spring", stiffness: 520, damping: 40 }} />}
            <span>{label}</span>
          </button>
        ))}
      </div>

      {/* bez vnořeného AnimatePresence: to blokovalo dokončení zavírací animace sheetu */}
        <motion.div key={pane} className="composer-pane" {...fade}>
          {pane === "loading" && (
            <div className="state" data-testid="analysis-loading">
              <Mascot mood="loading" size={76} />
              <div><strong>Počítám porci.</strong><p>Chvilka.</p></div>
            </div>
          )}

          {pane === "error" && error && (
            <div className="state" role="alert" data-testid="analysis-error">
              <Mascot mood="error" size={70} />
              <div>
                <strong>{error.offline ? "Bez internetu to nespočítám." : "Analýza se zasekla."}</strong>
                <p>{error.message} {error.offline ? "Zapiš z Uložených nebo ručně." : ""}</p>
                <div className="state-actions">
                  {lastRequest.current && <button type="button" className="text-button" onClick={() => lastRequest.current && run(lastRequest.current)}>Zkusit znovu</button>}
                  <button type="button" className="text-button text-button--muted" onClick={() => { setError(null); setManual({ ...EMPTY_MANUAL, name: lastRequest.current?.kind === "text" ? lastRequest.current.text.slice(0, 60) : "" }); }}>Zapsat ručně</button>
                </div>
              </div>
            </div>
          )}

          {pane === "text" && (
            <div className="composer-text">
              <textarea value={text} onChange={(event) => setText(event.target.value)} placeholder="Co jsi prasil?" aria-label="Popis jídla" />
              <button type="button" className="button-primary" disabled={!text.trim()} onClick={() => run({ kind: "text", text: text.trim() })}>Spočítat</button>
            </div>
          )}

          {pane === "photo" && (
            <div className="photo-options">
              <PhotoOption icon={<Camera size={22} />} title="Vyfotit jídlo" capture onFile={(file) => run({ kind: "photo", file, mode: "food" })} />
              <PhotoOption icon={<ScanText size={22} />} title="Vyfotit etiketu" capture onFile={(file) => run({ kind: "photo", file, mode: "label" })} />
              <PhotoOption icon={<ImagePlus size={22} />} title="Vybrat z galerie" onFile={(file) => run({ kind: "photo", file, mode: "food" })} />
            </div>
          )}

          {pane === "saved" && (
            customFoods.length ? (
              <div className="rows">
                {customFoods.map((food) => {
                  const source = sourceFromFood(food);
                  const amount = savedAmounts[source.key] ?? source.defaultAmount;
                  const isOpen = savedOpen === source.key;
                  const preview = macrosFor(source, amount);
                  return (
                    <div key={food.id} className={isOpen ? "saved-row is-open" : "saved-row"}>
                      <button type="button" aria-expanded={isOpen} onClick={() => setSavedOpen(isOpen ? null : source.key)}>
                        <span>
                          <strong>{source.name}</strong>
                          <small>{amountLabel(source, amount)}, {formatNumber(preview.protein)} g bílkovin, {formatNumber(preview.kcal, 0)} kcal</small>
                        </span>
                        <ChevronRight size={17} className="chevron" />
                      </button>
                      <div className="quick__panel" style={isOpen ? { gridTemplateRows: "1fr" } : undefined} {...(isOpen ? {} : { inert: "" })}>
                        <div>
                          <div className="quick__panel-inner">
                            <GramPicker source={source} amount={amount} onChange={(value) => setSavedAmounts((current) => ({ ...current, [source.key]: value }))} />
                            <button type="button" className="button-primary" onClick={() => save([itemFrom(source, amount)], "Z uložených jídel")}>Zapsat {amountLabel(source, amount)}</button>
                          </div>
                        </div>
                      </div>
                    </div>
                  );
                })}
              </div>
            ) : <p className="quiet">Uložená jídla přidáš v Mých jídlech nebo z detailu zapsaného jídla.</p>
          )}

          {pane === "result" && manual && (
            <div>
              <p className="result-comment">Doplň, co víš. Stačí bílkoviny a kalorie.</p>
              <ManualField label="Název" value={manual.name} onChange={(name) => setManual({ ...manual, name })} text />
              <ManualField label={manual.unit === "ml" ? "Objem" : "Gramy"} value={manual.grams} unit={manual.unit} onUnitToggle={() => setManual({ ...manual, unit: manual.unit === "ml" ? "g" : "ml" })} onChange={(grams) => setManual({ ...manual, grams })} />
              <ManualField label="Bílkoviny" value={manual.protein} unit="g" onChange={(protein) => setManual({ ...manual, protein })} />
              <ManualField label="Kalorie" value={manual.kcal} unit="kcal" onChange={(kcal) => setManual({ ...manual, kcal })} />
              <div className="composer-actions"><button type="button" className="button-primary" disabled={!manual.protein && !manual.kcal} onClick={saveManual}>Uložit jídlo</button></div>
            </div>
          )}

          {pane === "result" && !manual && (
            <div>
              {comment && <p className="result-comment">{comment}</p>}
              {drafts.map((draft, index) => (
                <motion.article key={draft.source.key} className="result-item" initial={{ opacity: 0, y: 8 }} animate={{ opacity: 1, y: 0 }} transition={{ duration: 0.3, delay: index * 0.05, ease: [0.22, 1, 0.36, 1] }}>
                  <div className="result-item__head">
                    <strong>{draft.source.name}</strong>
                    {drafts.length > 1 && (
                      <button type="button" className="icon-button" aria-label={`Odebrat ${draft.source.name}`} onClick={() => setDrafts((current) => current.filter((_, i) => i !== index))}><X size={15} /></button>
                    )}
                  </div>
                  <GramPicker source={draft.source} amount={draft.amount} onChange={(amount) => setDrafts((current) => current.map((value, i) => (i === index ? { ...value, amount } : value)))} />
                </motion.article>
              ))}
              <div className="result-total">
                <strong>{formatNumber(draftTotal.protein)} g bílkovin</strong>
                <span>{formatNumber(draftTotal.kcal, 0)} kcal<br />sacharidy {formatNumber(draftTotal.carbs, 0)} g</span>
              </div>
              <div className="composer-actions"><button type="button" className="button-primary" onClick={saveDrafts}>Uložit jídlo</button></div>
            </div>
          )}
        </motion.div>
    </Sheet>
  );
}

function PhotoOption({ icon, title, capture = false, onFile }: { icon: React.ReactNode; title: string; capture?: boolean; onFile: (file: File) => void }) {
  return (
    <label className="photo-option">
      {icon}
      <strong>{title}</strong>
      <input
        className="sr-only"
        type="file"
        accept="image/*"
        {...(capture ? { capture: "environment" as const } : {})}
        onChange={(event) => {
          const file = event.target.files?.[0];
          if (file) onFile(file);
          event.target.value = "";
        }}
      />
    </label>
  );
}

function ManualField({ label, value, onChange, unit, onUnitToggle, text = false }: { label: string; value: string; onChange: (value: string) => void; unit?: string; onUnitToggle?: () => void; text?: boolean }) {
  return (
    <div className="field-row">
      <span>{label}</span>
      <label>
        <input type={text ? "text" : "number"} inputMode={text ? "text" : "decimal"} value={value} onChange={(event) => onChange(event.target.value)} aria-label={label} placeholder={text ? "Co to bylo" : "0"} />
        {unit && (onUnitToggle
          ? <button type="button" className="unit-toggle" onClick={onUnitToggle} aria-label={`Jednotka ${unit}, přepnout na ${unit === "ml" ? "g" : "ml"}`}>{unit}</button>
          : <small>{unit}</small>)}
      </label>
    </div>
  );
}
