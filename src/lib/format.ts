const decimal = new Intl.NumberFormat("cs-CZ", {
  maximumFractionDigits: 1,
});

const integer = new Intl.NumberFormat("cs-CZ", {
  maximumFractionDigits: 0,
});

export const formatNumber = (value: number, digits = 1) =>
  digits === 0 ? integer.format(Math.round(value)) : decimal.format(value);

const fixed1 = new Intl.NumberFormat("cs-CZ", { minimumFractionDigits: 1, maximumFractionDigits: 1 });

/** Kilogramy vždy s jedním desetinným místem (84,0 – ne 84). */
export const formatKg = (value: number) => fixed1.format(value);

/** Změna se znaménkem a typografickým minusem: +0,3 / −0,4 / 0,0. */
export const formatDelta = (value: number, digits = 1) => {
  const rounded = Number(value.toFixed(digits));
  const body = digits === 0 ? formatNumber(Math.abs(rounded), 0) : fixed1.format(Math.abs(rounded));
  return rounded > 0 ? `+${body}` : rounded < 0 ? `−${body}` : body;
};

/** Čeština: 1 den, 2–4 dny, 5+ dní (a 0 dní). */
export const plural = (n: number, one: string, few: string, many: string) =>
  n === 1 ? one : n >= 2 && n <= 4 ? few : many;

export const displayFoodName = (value: string) =>
  value.replace(/\s+[—–-]\s+/g, ", ").replace(/,\s*\d+(?:[.,]\d+)?\s*g$/i, "");

export const dateKey = (date: Date) =>
  `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, "0")}-${String(date.getDate()).padStart(2, "0")}`;
