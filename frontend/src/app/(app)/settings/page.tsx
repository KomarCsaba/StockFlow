import { Settings } from "lucide-react";

import { ComingSoon } from "@/components/layout/coming-soon";

export const metadata = { title: "Beállítások" };

export default function Page() {
  return (
    <ComingSoon
      icon={Settings}
      title="Beállítások"
      description="Felhasználók és szerepkörök kezelése (admin, munkatárs, megtekintő)."
      step="V2: Jogosultságkezelés finomítása"
    />
  );
}
