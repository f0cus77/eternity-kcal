// Čárový kód → hodnoty z Open Food Facts (otevřená databáze potravin, bez klíče).
// Vrací položku ve stejném tvaru jako /api/analyze, takže telefon ji zpracuje stejně jako výsledek AI.
// Když kód databáze nezná nebo produkt nemá nutriční hodnoty, vrátí 404 a appka nabídne foto etikety.
const FIELDS = [
  "product_name", "product_name_cs", "generic_name_cs", "brands", "quantity",
  "product_quantity", "product_quantity_unit", "serving_quantity", "nutriments",
].join(",");

const num = (value) => {
  const n = Number(value);
  return Number.isFinite(n) && n >= 0 ? n : null;
};
const round = (value, decimals = 1) => Math.round(value * 10 ** decimals) / 10 ** decimals;

export default async function handler(request, response) {
  if (request.method !== "GET") {
    response.setHeader("Allow", "GET");
    return response.status(405).json({ error: "Použij GET." });
  }
  const code = String(request.query?.code || "").replace(/\D/g, "");
  if (code.length < 8 || code.length > 14) return response.status(400).json({ error: "Neplatný čárový kód." });

  let data;
  try {
    const off = await fetch(`https://world.openfoodfacts.org/api/v2/product/${code}.json?fields=${FIELDS}`, {
      headers: { "User-Agent": "Eternity/1.0 (kcal tracker)" },
      signal: AbortSignal.timeout(8_000),
    });
    if (off.status === 404) data = { status: 0 };
    else if (!off.ok) throw new Error(`OFF ${off.status}`);
    else data = await off.json();
  } catch (error) {
    console.error("Open Food Facts unreachable", error instanceof Error ? error.message : error);
    return response.status(502).json({ error: "Databáze potravin teď neodpovídá. Zkus vyfotit etiketu." });
  }

  const product = data?.status === 1 ? data.product : null;
  const n = product?.nutriments || {};
  const kcal = num(n["energy-kcal_100g"]) ?? (num(n["energy-kj_100g"]) != null ? num(n["energy-kj_100g"]) / 4.184 : null)
    ?? (num(n.energy_100g) != null ? num(n.energy_100g) / 4.184 : null);
  const protein = num(n.proteins_100g);
  if (!product || kcal == null || protein == null) {
    response.setHeader("Cache-Control", "public, max-age=600");
    return response.status(404).json({ notFound: true, error: product ? "Produkt v databázi nemá nutriční hodnoty." : "Tenhle kód databáze nezná." });
  }

  const quantityText = String(product.quantity || "").toLowerCase();
  const unit = product.product_quantity_unit === "ml" || /\d\s*(ml|cl|l)\b/.test(quantityText) ? "ml" : "g";
  const pack = num(product.product_quantity);
  const serving = num(product.serving_quantity);
  // porce: výrobcem uvedená porce, jinak celé balení, když je malé (nápoj do 600 ml, jídlo do 250 g), jinak 100
  const packLimit = unit === "ml" ? 600 : 250;
  const grams = Math.round(serving && serving >= 5 && serving <= 1_000 ? serving : pack && pack >= 5 && pack <= packLimit ? pack : 100);

  const name = String(product.product_name_cs || product.product_name || product.generic_name_cs || "Produkt").trim();
  const brand = String(product.brands || "").split(",")[0].trim();
  const brandWord = brand.split(/\s+/)[0]?.toLowerCase() || "";
  const fullName = brand && !name.toLowerCase().includes(brandWord) ? `${name} (${brand})` : name;

  response.setHeader("Cache-Control", "public, max-age=86400");
  return response.status(200).json({
    item: {
      name: fullName.slice(0, 80),
      unit,
      grams,
      per100g: {
        kcal: Math.round(Math.min(kcal, 1_000)),
        protein: round(Math.min(protein, 100)),
        carbs: round(Math.min(num(n.carbohydrates_100g) ?? 0, 100)),
      },
    },
    comment: `Z databáze Open Food Facts (${code}). Hodnoty na 100 ${unit} od výrobce, porci si uprav.`,
  });
}
