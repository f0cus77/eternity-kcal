import { Minus, Plus } from "lucide-react";

import { formatNumber } from "@/lib/format";
import { macrosFor, type PortionSource } from "@/lib/portion";

interface Props {
  source: PortionSource;
  amount: number;
  onChange: (amount: number) => void;
}

const GRAM_PRESETS = [50, 100, 150, 200, 250, 300];
const ML_PRESETS = [100, 200, 250, 330, 500];

/** jednotka množství u gramových zdrojů: g, nebo ml u položek s hodnotami na 100 ml */
export const measureUnit = (source: PortionSource) => (source.measure === "ml" ? "ml" : "g");
const MAX_GRAMS = 2000;

/** kusy („ks“): celé počty a bez ×, třeba „3 ks“ */
const isPieces = (source: PortionSource) => source.servingLabel === "ks";

export const amountLabel = (source: PortionSource, amount: number) =>
  source.unit === "grams"
    ? `${formatNumber(amount, 0)} ${measureUnit(source)}`
    : `${isPieces(source) ? `${formatNumber(amount)} ks` : `${formatNumber(amount)}× ${source.servingLabel ?? "porce"}`}${source.baseGrams ? `, ${formatNumber(source.baseGrams * amount, 0)} g` : ""}`;

/** Výběr množství: předvolby + jemné kroky. Živý přepočet bílkovin a kcal. */
export default function GramPicker({ source, amount, onChange }: Props) {
  const isGrams = source.unit === "grams";
  const presets = isGrams
    ? [...new Set([...(source.measure === "ml" ? ML_PRESETS : GRAM_PRESETS), Math.round(source.baseGrams), Math.round(source.defaultAmount)])].filter((value) => value > 0).sort((a, b) => a - b)
    : Array.from({ length: source.maxServings ?? 4 }, (_, index) => index + 1);
  const pieces = isPieces(source);
  const step = isGrams ? (amount < 50 ? 5 : 10) : pieces ? 1 : 0.5;
  const min = isGrams ? 5 : pieces ? 1 : 0.5;
  const max = isGrams ? MAX_GRAMS : pieces ? 20 : 10;
  const set = (value: number) => onChange(Math.min(max, Math.max(min, Math.round(value * 10) / 10)));
  const preview = macrosFor(source, amount);

  return (
    <div className="gram-picker">
      <div className="gram-presets" role="group" aria-label="Předvolby množství">
        {presets.map((value) => (
          <button key={value} type="button" className={value === amount ? "chip is-active" : "chip"} aria-pressed={value === amount} onClick={() => set(value)}>
            {isGrams ? `${value} ${measureUnit(source)}` : pieces ? `${value} ks` : `${value}×`}
          </button>
        ))}
      </div>
      <div className="gram-stepper">
        <button type="button" className="step-button" aria-label="Méně" onClick={() => set(amount - step)} disabled={amount <= min}><Minus size={17} /></button>
        <label className="step-value">
          <input
            type="number"
            inputMode="decimal"
            value={amount}
            min={min}
            max={max}
            aria-label={isGrams ? (source.measure === "ml" ? "Mililitry" : "Gramy") : pieces ? "Počet kusů" : "Počet porcí"}
            onChange={(event) => {
              const value = Number(event.target.value.replace(",", "."));
              if (Number.isFinite(value) && value > 0) onChange(Math.min(max, value));
            }}
          />
          <span>{isGrams ? measureUnit(source) : pieces ? "ks" : "×"}</span>
        </label>
        <button type="button" className="step-button" aria-label="Více" onClick={() => set(amount + step)} disabled={amount >= max}><Plus size={17} /></button>
        <p className="step-preview"><strong>{formatNumber(preview.protein)} g</strong> bílkovin<br />{formatNumber(preview.kcal, 0)} kcal</p>
      </div>
    </div>
  );
}
