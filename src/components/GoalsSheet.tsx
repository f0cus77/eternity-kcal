import { useEffect, useMemo, useState } from "react";

import GlassSlider from "@/components/GlassSlider";
import Sheet from "@/components/Sheet";
import { useUserSettings } from "@/hooks/useUserSettings";
import { FALLBACK_WEIGHT, stepsKcal, strengthKcal } from "@/lib/activity";
import { dateKey, formatNumber } from "@/lib/format";
import { currentWeight, readProfile, writeProfile } from "@/lib/profile-storage";

const MIN = 500;
const MAX = 4000;
const STEP = 50;
const WEEK = 7 * 86400000;

interface Props {
  open: boolean;
  onClose: () => void;
}

/**
 * Jediné místo pro cíle (dřív GoalSheet na Dnes a EditGoalModal v Historii): denní kcal sliderem,
 * bílkoviny, cílová váha a za kolik týdnů. Cílovou váhu nechat prázdnou = profil se nemění.
 */
export default function GoalsSheet({ open, onClose }: Props) {
  const { settings, updateGoals } = useUserSettings();
  const [kcal, setKcal] = useState(settings.goals.kcal);
  const [protein, setProtein] = useState("");
  const [target, setTarget] = useState("");
  const [weeks, setWeeks] = useState("");

  useEffect(() => {
    if (!open) return;
    const profile = readProfile();
    setKcal(Math.min(MAX, Math.max(MIN, Math.round(settings.goals.kcal / STEP) * STEP)));
    setProtein(String(settings.goals.protein));
    setTarget(profile?.target_weight_kg ? String(profile.target_weight_kg) : "");
    const left = profile?.target_date ? Math.round((new Date(`${profile.target_date}T12:00:00`).getTime() - Date.now()) / WEEK) : 12;
    setWeeks(String(Math.max(1, left)));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [open]);

  const weight = currentWeight();
  const numbers = { protein: Number(protein), target: Number(target.replace(",", ".")), weeks: Math.max(1, Number(weeks) || 1) };
  const targetDate = useMemo(() => new Date(Date.now() + numbers.weeks * WEEK), [numbers.weeks]);
  const hasTarget = target.trim() !== "";
  const targetValid = !hasTarget || (numbers.target >= 30 && numbers.target <= 300);
  const valid = numbers.protein > 0 && targetValid;
  const perWeek = weight && hasTarget && targetValid ? Math.abs(weight - numbers.target) / numbers.weeks : 0;

  const save = async () => {
    if (!valid) return;
    if (hasTarget) {
      const existing = readProfile();
      writeProfile({
        weight_kg: existing?.weight_kg ?? weight ?? numbers.target,
        target_weight_kg: numbers.target,
        target_date: dateKey(targetDate),
        goal: numbers.target < (weight ?? numbers.target) ? "lose_weight" : "gain_weight",
        created_at: existing?.created_at ?? new Date().toISOString(),
        tdee: existing?.tdee ?? kcal,
        daily_calorie_goal: kcal,
      });
    }
    await updateGoals({ ...settings.goals, kcal, protein: numbers.protein });
    onClose();
  };

  return (
    <Sheet open={open} onClose={onClose} title="Cíle" label="Upravit cíle">
      <p className="goal-value"><strong className="num">{formatNumber(kcal, 0)}</strong><span>kcal denně</span></p>
      <GlassSlider value={kcal} min={MIN} max={MAX} step={STEP} label="Denní cíl kalorií" onChange={setKcal} />
      <div className="goal-scale" aria-hidden="true"><span>{formatNumber(MIN, 0)}</span><span>{formatNumber(MAX, 0)}</span></div>
      <p className="field-note">
        Cíl je pro běžný den. Silový trénink přidá <b>+{formatNumber(strengthKcal(weight), 0)} kcal</b>, 10 000 kroků <b>+{formatNumber(stepsKcal(10000, weight), 0)} kcal</b>
        {weight ? <> podle tvé váhy {formatNumber(weight)} kg.</> : <> – zatím podle {FALLBACK_WEIGHT} kg, přesněji po zapsání váhy.</>}
      </p>

      <div className="goals-fields">
        <Field label="Bílkoviny denně" value={protein} onChange={setProtein} unit="g" />
        <Field label="Cílová váha" value={target} onChange={setTarget} unit="kg" decimal placeholder="–" />
        <Field label="Za kolik týdnů" value={weeks} onChange={setWeeks} unit="týdnů" disabled={!hasTarget} />
      </div>
      {!targetValid ? (
        <p className="field-note field-note--error" role="alert">Cílová váha mezi 30 a 300 kg, nebo nech prázdné.</p>
      ) : weight && hasTarget ? (
        <p className="field-note">
          Z <b>{formatNumber(weight)} kg</b> na <b>{formatNumber(numbers.target)} kg</b> do {targetDate.toLocaleDateString("cs-CZ", { day: "numeric", month: "long", year: "numeric" })}.
          <br />
          To je {formatNumber(perWeek)} kg týdně.
        </p>
      ) : !hasTarget ? <p className="field-note">Bez cílové váhy počítá chytrý cíl s −0,5 kg týdně.</p> : null}
      <div className="sheet-actions"><button type="button" className="button-primary" onClick={save} disabled={!valid}>Uložit cíle</button></div>
    </Sheet>
  );
}

function Field({ label, value, onChange, unit, decimal = false, placeholder, disabled = false }: { label: string; value: string; onChange: (value: string) => void; unit: string; decimal?: boolean; placeholder?: string; disabled?: boolean }) {
  return (
    <div className="field-row" aria-disabled={disabled || undefined}>
      <span>{label}</span>
      <label>
        <input type="number" step="any" inputMode={decimal ? "decimal" : "numeric"} value={value} placeholder={placeholder} disabled={disabled} onChange={(event) => onChange(event.target.value)} aria-label={label} />
        <small>{unit}</small>
      </label>
    </div>
  );
}
