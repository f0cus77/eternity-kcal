import { useMemo, useSyncExternalStore } from "react";

import { bodyRevision, currentWeight, readProfile, readWeightLog, subscribeBody } from "@/lib/profile-storage";

/** Váhy a profil z úložiště; obrazovka se překreslí po každém zápisu váhy nebo cílů. */
export function useBody() {
  const revision = useSyncExternalStore(subscribeBody, bodyRevision);
  return useMemo(() => ({ weights: readWeightLog(), profile: readProfile(), weight: currentWeight(), revision }), [revision]);
}
