import { useState } from "react";

interface Props {
  value: number;
  min: number;
  max: number;
  step: number;
  label: string;
  onChange: (value: number) => void;
}

/**
 * Slider ve stylu iOS: tenká dráha v barvách maskota a bílá pilulka. Při tažení se pilulka zvětší
 * a změní ve skleněnou čočku, přes kterou prosvítá dráha. Ovládá ho skutečný <input type="range">
 * (klávesnice, čtečka obrazovky), vizuální táhlo je jen nad ním.
 */
export default function GlassSlider({ value, min, max, step, label, onChange }: Props) {
  const [active, setActive] = useState(false);
  const pct = (value - min) / (max - min);

  return (
    <div className={active ? "glass-slider is-active" : "glass-slider"} style={{ ["--pct" as string]: pct.toFixed(4) }}>
      <div className="gs-track" aria-hidden="true"><i className="gs-fill" /></div>
      <i className="gs-thumb" aria-hidden="true" />
      <input
        className="gs-input"
        type="range"
        min={min}
        max={max}
        step={step}
        value={value}
        aria-label={label}
        onChange={(event) => onChange(Number(event.target.value))}
        onPointerDown={() => setActive(true)}
        onPointerUp={() => setActive(false)}
        onPointerCancel={() => setActive(false)}
        onBlur={() => setActive(false)}
      />
    </div>
  );
}
