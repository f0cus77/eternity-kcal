import { displayFoodName, formatNumber } from "@/lib/format";
import type { MealEntry } from "@/types/nutrition";

interface Props {
  meal: MealEntry;
  onClick: () => void;
}

export const mealName = (meal: MealEntry) => meal.items.map((item) => displayFoodName(item.name)).join(", ") || "Jídlo";

/** Řádek zapsaného jídla: bílkoviny vlevo, název a porce uprostřed, čas vpravo. */
export default function MealCard({ meal, onClick }: Props) {
  const grams = meal.items.reduce((sum, item) => sum + (item.grams ?? 0), 0);
  const ml = meal.items.reduce((sum, item) => sum + (item.ml ?? 0), 0);
  const protein = meal.total.protein;
  return (
    <button type="button" onClick={onClick} className="meal-row">
      <span className={protein > 0 ? "badge" : "badge badge--empty"} aria-label={`${formatNumber(protein)} g bílkovin`}>
        {protein > 0 ? formatNumber(protein, protein >= 100 ? 0 : 1) : "–"}
      </span>
      <span>
        <strong>{mealName(meal)}</strong>
        <small>{grams > 0 ? `${formatNumber(grams, 0)} g, ` : ""}{ml > 0 ? `${formatNumber(ml, 0)} ml, ` : ""}{formatNumber(meal.total.kcal, 0)} kcal</small>
      </span>
      <time dateTime={new Date(meal.timestamp).toISOString()}>{new Date(meal.timestamp).toLocaleTimeString("cs-CZ", { hour: "2-digit", minute: "2-digit" })}</time>
    </button>
  );
}
