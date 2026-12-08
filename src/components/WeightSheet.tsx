import { useEffect, useState } from "react";

import Sheet from "@/components/Sheet";
import { currentWeight, recordWeight } from "@/lib/profile-storage";

export default function WeightSheet({ open, onClose, onSaved }: { open: boolean; onClose: () => void; onSaved: () => void }) {
  const [value, setValue] = useState("");

  useEffect(() => {
    if (open) setValue(String(currentWeight() ?? ""));
  }, [open]);

  const weight = Number(value.replace(",", "."));
  const valid = weight >= 30 && weight <= 300;

  const save = () => {
    if (!valid) return;
    recordWeight(Math.round(weight * 10) / 10);
    onSaved();
    onClose();
  };

  return (
    <Sheet open={open} onClose={onClose} title="Dnešní váha" label="Zapsat váhu">
      <div className="big-input">
        <input type="number" inputMode="decimal" step="0.1" value={value} onChange={(event) => setValue(event.target.value)} onKeyDown={(event) => { if (event.key === "Enter") save(); }} aria-label="Váha v kilogramech" />
        <span>kg</span>
      </div>
      <p className="field-note" style={{ textAlign: "center" }}>Ideálně ráno nalačno. Trend počítám z průměru.</p>
      <div className="sheet-actions"><button type="button" className="button-primary" onClick={save} disabled={!valid}>Uložit váhu</button></div>
    </Sheet>
  );
}
