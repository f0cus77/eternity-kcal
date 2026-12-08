import { useEffect, useRef, useState } from "react";
import { animate, useReducedMotion } from "framer-motion";

import { formatNumber } from "@/lib/format";

/** Číslo, které se při změně odroluje na novou hodnotu (zpožděně, až maskot „spolkne“ jídlo). */
export default function RollingNumber({ value, delay = 0, digits = 1 }: { value: number; delay?: number; digits?: number }) {
  const reduce = useReducedMotion();
  const [shown, setShown] = useState(value);
  const current = useRef(value);

  useEffect(() => {
    if (reduce || Math.abs(value - current.current) < 0.05) {
      current.current = value;
      setShown(value);
      return;
    }
    const controls = animate(current.current, value, {
      duration: 0.7,
      delay,
      ease: [0.22, 1, 0.36, 1],
      onUpdate: (latest) => { current.current = latest; setShown(latest); },
    });
    return () => controls.stop();
  }, [value, delay, reduce]);

  return <>{formatNumber(digits === 0 ? Math.round(shown) : Math.round(shown * 10) / 10, digits)}</>;
}
