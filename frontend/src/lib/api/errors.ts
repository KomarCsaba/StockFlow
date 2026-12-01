import { ApiError } from "./client";

const FIELD_MESSAGES: Record<string, string> = {
  required: "Kötelező mező.",
  invalid: "Érvénytelen érték.",
  too_long: "Túl hosszú.",
  too_short: "Túl rövid (jelszónál legalább 10 karakter).",
  too_small: "Túl kicsi érték.",
  too_large: "Túl nagy érték.",
  not_found: "Nem létezik.",
  taken: "Ez az érték már foglalt.",
  duplicate: "Ez a termék már szerepel egy másik tételben.",
  archived: "Archivált termék.",
  same_as_source: "A célraktár nem egyezhet a forrásraktárral.",
  wrong_password: "A jelenlegi jelszó nem helyes.",
  same_as_email: "A jelszó nem egyezhet az e-mail-címmel.",
  same_as_current: "Az új jelszó nem egyezhet a jelenlegivel.",
  not_customer: "Ez a partner csak beszállító, rendelést nem adhat le.",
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
  tax_number_taken: "Ezzel az adószámmal már létezik partner.",
  partner_has_orders: "A partnernek vannak vevői rendelései, ezért vevő (vagy mindkettő) típusú kell maradjon.",
  partner_archived: "Archivált partner nem szerkeszthető. Előbb állítsd vissza.",
  partner_has_open_orders: "A partnernek nyitott rendelései vannak, ezért most nem archiválható.",
  partner_in_use: "A partnerhez már tartozik rendelés vagy szállítás, ezért csak archiválható.",
  insufficient_stock: "Nincs elég szabad készlet.",
  not_correctable: "Csak bevételezés korrigálható; rendelést és áthelyezést a saját folyamatukban lehet visszafordítani.",
  correction_exceeds_receipt: "A korrekció nagyobb, mint a bevételezésből még fennmaradó mennyiség.",
  invalid_transition: "A rendelés közben más állapotba került. Frissítsd az oldalt.",
  order_empty: "Tétel nélküli rendelés nem igazolható vissza.",
  order_not_reserved: "A rendeléshez nem tartozik aktív készletfoglalás.",
  email_taken: "Ezzel az e-mail-címmel már létezik felhasználó.",
  cannot_demote_self: "A saját admin jogodat nem veheted el, és magadat nem tilthatod le. Kérj meg egy másik admint.",
  last_admin: "Legalább egy aktív adminisztrátornak maradnia kell.",
  forbidden: "Ehhez a művelethez nincs jogosultságod.",
  unauthorized: "Lejárt a munkamenet. Jelentkezz be újra.",
  validation_failed: "Ellenőrizd a megadott adatokat.",
  not_found: "A keresett elem nem található.",
};

export function errorMessage(err: unknown, fallback = "Váratlan hiba történt. Próbáld újra."): string {
  if (err instanceof ApiError) return CODE_MESSAGES[err.code] ?? fallback;
  return fallback;
}
