import { Warehouse } from "lucide-react";

import { ComingSoon } from "@/components/layout/coming-soon";

export const metadata = { title: "Raktárak" };

export default function Page() {
  return (
    <ComingSoon
      icon={Warehouse}
      title="Raktárak"
      description="Raktáronkénti készlet, szabad és foglalt mennyiségek, bevételezés és áthelyezés."
      step="V1 · 3. lépés: Raktárkezelés"
    />
  );
}
