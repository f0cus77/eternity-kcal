import { useEffect, useState } from "react";

import GlassSlider from "@/components/GlassSlider";
import Sheet from "@/components/Sheet";
import { useUserSettings } from "@/hooks/useUserSettings";
import { activityKcal, FALLBACK_WEIGHT } from "@/lib/activity";
import { formatNumber } from "@/lib/format";
import { currentWeight } from "@/lib/profile-storage";

const MIN = 500;
const MAX = 4000;
const STEP = 50;

interface Props {
  open: boolean;
  onClose: () => void;
}

/** Denní cíl kcal jedním sliderem. Trénink a kroky se k němu přičítají zvlášť po dnech. */
export default function GoalSheet({ open, onClose }: Props) {
  const { settings, updateGoals } = useUserSettings();
  const [kcal, setKcal] = useState(settings.goals.kcal);

  useEffect(() => {
    if (open) setKcal(Math.min(MAX, Math.max(MIN, Math.round(settings.goals.kcal / STEP) * STEP)));
  }, [open, settings.goals.kcal]);

  const weight = currentWeight();
  const save = async () => {
    await updateGoals({ ...settings.goals, kcal });
    onClose();
  };

  return (
    <Sheet open={open} onClose={onClose} title="Denní cíl" label="Denní cíl kalorií">
      <p className="goal-value"><strong>{formatNumber(kcal, 0)}</strong><span>kcal denně</span></p>
      <GlassSlider value={kcal} min={MIN} max={MAX} step={STEP} label="Denní cíl kalorií" onChange={setKcal} />
      <div className="goal-scale" aria-hidden="true"><span>{formatNumber(MIN, 0)}</span><span>{formatNumber(MAX, 0)}</span></div>
      <p className="field-note">
        Cíl je pro běžný den. Silový trénink přidá <b>+{formatNumber(activityKcal("strength", weight), 0)} kcal</b> a 10 000 kroků <b>+{formatNumber(activityKcal("steps", weight), 0)} kcal</b>
        {weight ? <> podle tvé váhy {formatNumber(weight)} kg.</> : <> – zatím podle {FALLBACK_WEIGHT} kg, přesněji po zapsání váhy v Historii.</>}
      </p>
      <div className="sheet-actions"><button type="button" className="button-primary" onClick={save} disabled={kcal === settings.goals.kcal}>Uložit cíl</button></div>
    </Sheet>
  );
}
