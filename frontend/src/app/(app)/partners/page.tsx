import { Users } from "lucide-react";

import { ComingSoon } from "@/components/layout/coming-soon";

export const metadata = { title: "Partnerek" };

export default function Page() {
  return (
    <ComingSoon
      icon={Users}
      title="Partnerek"
      description="Vevők és beszállítók adatai, kapcsolattartók és rendelési előzmények."
      step="V1 · 2. lépés: Termékek és partnerek"
    />
  );
}
