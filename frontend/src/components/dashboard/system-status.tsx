"use client";

import { CircleCheck, CircleX } from "lucide-react";
import { useEffect, useState } from "react";

import { Badge } from "@/components/ui/badge";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { api } from "@/lib/api/client";
import type { HealthResponse } from "@/types/api";

export function SystemStatus() {
  const [health, setHealth] = useState<HealthResponse | null>(null);
  const [failed, setFailed] = useState(false);

  useEffect(() => {
    api.get<HealthResponse>("/health").then(setHealth).catch(() => setFailed(true));
  }, []);

  const rows: [string, boolean | null][] = [
    ["Perl API (Mojolicious)", failed ? false : health ? true : null],
    ["PostgreSQL", failed ? false : health ? health.database === "ok" : null],
  ];

  return (
    <Card>
      <CardHeader>
        <CardTitle>Rendszerállapot</CardTitle>
        <CardDescription>
          {health ? `Backend verzió: ${health.version}` : "A backend elérhetőségének ellenőrzése"}
        </CardDescription>
      </CardHeader>
      <CardContent className="flex flex-col gap-3">
        {rows.map(([label, ok]) => (
          <div key={label} className="flex items-center justify-between text-sm">
            <span>{label}</span>
            {ok === null ? (
              <Skeleton className="h-5 w-20" />
            ) : ok ? (
              <Badge variant="success"><CircleCheck /> Elérhető</Badge>
            ) : (
              <Badge variant="destructive"><CircleX /> Nem elérhető</Badge>
            )}
          </div>
        ))}
      </CardContent>
    </Card>
  );
}
