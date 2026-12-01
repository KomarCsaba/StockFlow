import { ChartColumn } from "lucide-react";

import { ComingSoon } from "@/components/layout/coming-soon";

export const metadata = { title: "Kimutatások" };

export default function Page() {
  return (
    <ComingSoon
      icon={ChartColumn}
      title="Kimutatások"
      description="Készletérték, értékesítési statisztikák, alacsony készletű termékek és CSV-export."
      step="V1 · 5. lépés: Dashboard és tesztek"
    />
  );
}
