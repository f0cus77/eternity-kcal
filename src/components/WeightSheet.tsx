import { useEffect, useState } from "react";

import Sheet from "@/components/Sheet";
import { currentWeight, recordWeight } from "@/lib/profile-storage";

export default function WeightSheet({ open, onClose, onSaved }: { open: boolean; onClose: () => void; onSaved?: (weightKg: number) => void }) {
  const [value, setValue] = useState("");
  const [failed, setFailed] = useState(false);

  useEffect(() => {
    if (open) { setValue(String(currentWeight() ?? "")); setFailed(false); }
  }, [open]);

  const weight = Number(value.replace(",", "."));
  const valid = weight >= 30 && weight <= 300;

  const save = () => {
    if (!valid) return;
    const rounded = Math.round(weight * 10) / 10;
    // plné úložiště → okno zůstane otevřené s hláškou, nic se netváří jako uložené
    if (!recordWeight(rounded)) { setFailed(true); return; }
    onSaved?.(rounded);
    onClose();
  };

  return (
    <Sheet open={open} onClose={onClose} title="Dnešní váha" label="Zapsat váhu">
      <div className="big-input">
        <input type="number" inputMode="decimal" step="0.1" value={value} onChange={(event) => { setValue(event.target.value); setFailed(false); }} onKeyDown={(event) => { if (event.key === "Enter") save(); }} aria-label="Váha v kilogramech" aria-invalid={failed || undefined} aria-describedby="weight-note" />
        <span>kg</span>
      </div>
      {failed
        ? <p id="weight-note" className="field-note field-note--error" role="alert" style={{ textAlign: "center" }}>Váha se neuložila, úložiště prohlížeče je plné. Uvolni místo v&nbsp;telefonu a&nbsp;zkus to znovu.</p>
        : <p id="weight-note" className="field-note" style={{ textAlign: "center" }}>Ideálně ráno po probuzení. Trend počítám z průměru, denní výkyvy nevadí.</p>}
      <div className="sheet-actions"><button type="button" className="button-primary" onClick={save} disabled={!valid}>Uložit váhu</button></div>
    </Sheet>
  );
}
