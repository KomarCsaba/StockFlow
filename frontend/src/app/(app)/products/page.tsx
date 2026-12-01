import { Package } from "lucide-react";

import { ComingSoon } from "@/components/layout/coming-soon";

export const metadata = { title: "Termékek" };

export default function Page() {
  return (
    <ComingSoon
      icon={Package}
      title="Termékek"
      description="Kereshető, rendezhető terméklista, modális szerkesztő, kategóriák és archiválás."
      step="V1 · 2. lépés: Termékek és partnerek"
    />
  );
}
