import { ArrowLeftRight } from "lucide-react";

import { ComingSoon } from "@/components/layout/coming-soon";

export const metadata = { title: "Készletmozgások" };

export default function Page() {
  return (
    <ComingSoon
      icon={ArrowLeftRight}
      title="Készletmozgások"
      description="A módosíthatatlan készletnapló: ki, mit, mennyit, melyik raktárban és miért mozgatott."
      step="V1 · 3. lépés: Raktárkezelés"
    />
  );
}
