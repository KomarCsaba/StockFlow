import { ShoppingCart } from "lucide-react";

import { ComingSoon } from "@/components/layout/coming-soon";

export const metadata = { title: "Rendelések" };

export default function Page() {
  return (
    <ComingSoon
      icon={ShoppingCart}
      title="Rendelések"
      description="Vevői rendelések állapotgéppel (piszkozat → visszaigazolt → teljesítés alatt → teljesített) és tranzakciós készletfoglalással."
      step="V1 · 4. lépés: Rendeléskezelés"
    />
  );
}
