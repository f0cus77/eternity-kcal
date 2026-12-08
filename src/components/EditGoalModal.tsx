import { useEffect, useMemo, useState } from "react";

import Sheet from "@/components/Sheet";
import { useUserSettings } from "@/hooks/useUserSettings";
import { dateKey, formatNumber } from "@/lib/format";
import { currentWeight, readProfile, writeProfile } from "@/lib/profile-storage";

interface EditGoalModalProps {
  open: boolean;
  onClose: () => void;
  onSaved: () => void;
}

const WEEK = 7 * 86400000;

export default function EditGoalModal({ open, onClose, onSaved }: EditGoalModalProps) {
  const { settings, updateGoals } = useUserSettings();
  const [protein, setProtein] = useState("");
  const [kcal, setKcal] = useState("");
  const [target, setTarget] = useState("");
  const [weeks, setWeeks] = useState("");

  useEffect(() => {
    if (!open) return;
    const profile = readProfile();
    setProtein(String(settings.goals.protein));
    setKcal(String(settings.goals.kcal));
    setTarget(profile ? String(profile.target_weight_kg) : "");
    const left = profile?.target_date ? Math.round((new Date(`${profile.target_date}T12:00:00`).getTime() - Date.now()) / WEEK) : 12;
    setWeeks(String(Math.max(1, left)));
  }, [open, settings.goals.protein, settings.goals.kcal]);

  const numbers = { protein: Number(protein), kcal: Number(kcal), target: Number(String(target).replace(",", ".")), weeks: Math.max(1, Number(weeks) || 1) };
  const weight = currentWeight();
  const targetDate = useMemo(() => new Date(Date.now() + numbers.weeks * WEEK), [numbers.weeks]);
  const perWeek = weight && numbers.target ? Math.abs(weight - numbers.target) / numbers.weeks : 0;
  const valid = numbers.protein > 0 && numbers.kcal > 0 && numbers.target > 0;

  const save = async () => {
    if (!valid) return;
    const existing = readProfile();
    writeProfile({
      weight_kg: existing?.weight_kg ?? weight ?? numbers.target,
      target_weight_kg: numbers.target,
      target_date: dateKey(targetDate),
      goal: numbers.target < (weight ?? numbers.target) ? "lose_weight" : "gain_weight",
      created_at: existing?.created_at ?? new Date().toISOString(),
      tdee: existing?.tdee ?? numbers.kcal,
      daily_calorie_goal: numbers.kcal,
    });
    await updateGoals({ ...settings.goals, kcal: numbers.kcal, protein: numbers.protein });
    onSaved();
    onClose();
  };

  return (
    <Sheet open={open} onClose={onClose} title="Cíle" label="Upravit cíle">
      <Field label="Bílkoviny denně" value={protein} onChange={setProtein} unit="g" />
      <Field label="Kalorie denně" value={kcal} onChange={setKcal} unit="kcal" />
      <Field label="Cílová váha" value={target} onChange={setTarget} unit="kg" decimal />
      <Field label="Za kolik týdnů" value={weeks} onChange={setWeeks} unit="týdnů" />
      {weight && numbers.target > 0 && (
        <p className="field-note">
          Z <b>{formatNumber(weight)} kg</b> na <b>{formatNumber(numbers.target)} kg</b> do {targetDate.toLocaleDateString("cs-CZ", { day: "numeric", month: "long", year: "numeric" })}.
          <br />
          To je {formatNumber(perWeek)} kg týdně.
        </p>
      )}
      <div className="sheet-actions"><button type="button" className="button-primary" onClick={save} disabled={!valid}>Uložit cíle</button></div>
    </Sheet>
  );
}

function Field({ label, value, onChange, unit, decimal = false }: { label: string; value: string; onChange: (value: string) => void; unit: string; decimal?: boolean }) {
  return (
    <div className="field-row">
      <span>{label}</span>
      <label>
        <input type="number" inputMode={decimal ? "decimal" : "numeric"} value={value} onChange={(event) => onChange(event.target.value)} aria-label={label} />
        <small>{unit}</small>
      </label>
    </div>
  );
}
