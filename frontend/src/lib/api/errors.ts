import { ApiError } from "./client";

const FIELD_MESSAGES: Record<string, string> = {
  required: "Kötelező mező.",
  invalid: "Érvénytelen érték.",
  too_long: "Túl hosszú.",
  too_short: "Túl rövid.",
  too_small: "Túl kicsi érték.",
  too_large: "Túl nagy érték.",
  not_found: "Nem létezik.",
  taken: "Ez az érték már foglalt.",
};

export function fieldErrors(err: unknown): Record<string, string> {
  if (!(err instanceof ApiError) || !err.details) return {};
  return Object.fromEntries(
    Object.entries(err.details)
      .filter(([, v]) => typeof v === "string")
      .map(([k, v]) => [k, FIELD_MESSAGES[v as string] ?? "Érvénytelen érték."]),
  );
}

const CODE_MESSAGES: Record<string, string> = {
  sku_taken: "Ez a cikkszám már foglalt.",
  sku_locked: "A cikkszám nem módosítható, mert már készletmozgás vagy rendelés hivatkozik rá.",
  product_archived: "Archivált termék nem szerkeszthető. Előbb állítsd vissza.",
  product_in_open_orders: "A termék nyitott rendelésen szerepel, ezért most nem archiválható.",
  product_in_use: "A termékhez már tartozik készletmozgás vagy rendelés, ezért csak archiválható.",
  forbidden: "Ehhez a művelethez nincs jogosultságod.",
  unauthorized: "Lejárt a munkamenet. Jelentkezz be újra.",
  validation_failed: "Ellenőrizd a megadott adatokat.",
  not_found: "A keresett elem nem található.",
};

export function errorMessage(err: unknown, fallback = "Váratlan hiba történt. Próbáld újra."): string {
  if (err instanceof ApiError) return CODE_MESSAGES[err.code] ?? fallback;
  return fallback;
}
