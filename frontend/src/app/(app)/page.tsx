import { ChartColumn, ClipboardList, Package, TriangleAlert, Wallet, type LucideIcon } from "lucide-react";

import { ComingSoon } from "@/components/layout/coming-soon";
import { SystemStatus } from "@/components/dashboard/system-status";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";

const KPIS: { label: string; hint: string; icon: LucideIcon }[] = [
  { label: "Aktív termékek", hint: "Új termékek ebben a hónapban", icon: Package },
  { label: "Készletérték", hint: "Beszerzési áron", icon: Wallet },
  { label: "Nyitott rendelések", hint: "Teljesítésre várók", icon: ClipboardList },
  { label: "Alacsony készlet", hint: "Figyelmet igényel", icon: TriangleAlert },
];

export default function DashboardPage() {
  return (
    <div className="flex flex-col gap-6">
      <div className="grid gap-4 md:grid-cols-2 xl:grid-cols-4">
        {KPIS.map(({ label, hint, icon: Icon }) => (
          <Card key={label} className="gap-3">
            <CardHeader className="flex flex-row items-center justify-between">
              <CardTitle className="text-sm font-medium text-muted-foreground">{label}</CardTitle>
              <Icon className="size-4 text-muted-foreground" />
            </CardHeader>
            <CardContent>
              <div className="text-2xl font-semibold tracking-tight text-muted-foreground/60">—</div>
              <p className="mt-1 text-xs text-muted-foreground">{hint}</p>
            </CardContent>
          </Card>
        ))}
      </div>

      <div className="grid gap-4 xl:grid-cols-3">
        <div className="xl:col-span-2">
          <ComingSoon
            icon={ChartColumn}
            title="Értékesítési diagram és legutóbbi rendelések"
            description="A KPI-k, a 7/30/90 napos értékesítési grafikon és a rendelések táblázata a Perl API dashboard végpontjából töltődik majd."
            step="V1 · 5. lépés: Dashboard és tesztek"
          />
        </div>
        <SystemStatus />
      </div>
    </div>
  );
}
