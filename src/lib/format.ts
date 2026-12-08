const decimal = new Intl.NumberFormat("cs-CZ", {
  maximumFractionDigits: 1,
});

const integer = new Intl.NumberFormat("cs-CZ", {
  maximumFractionDigits: 0,
});

export const formatNumber = (value: number, digits = 1) =>
  digits === 0 ? integer.format(Math.round(value)) : decimal.format(value);

export const displayFoodName = (value: string) =>
  value.replace(/\s+[—–-]\s+/g, ", ").replace(/,\s*\d+(?:[.,]\d+)?\s*g$/i, "");

export const dateKey = (date: Date) =>
  `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, "0")}-${String(date.getDate()).padStart(2, "0")}`;
