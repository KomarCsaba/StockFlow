import type { LucideIcon } from "lucide-react";

import { Card, CardContent } from "@/components/ui/card";

// Magyarázó üres állapot még el nem készült modulokhoz. Jelenleg egyik oldal sem használja.
export function ComingSoon({ icon: Icon, title, description, step }: {
  icon: LucideIcon;
  title: string;
  description: string;
  step: string;
}) {
  return (
    <Card className="border-dashed">
      <CardContent className="flex flex-col items-center gap-3 py-16 text-center">
        <div className="flex size-12 items-center justify-center rounded-full bg-primary/10 text-primary">
          <Icon className="size-6" />
        </div>
        <h2 className="text-lg font-semibold">{title}</h2>
        <p className="max-w-md text-sm text-muted-foreground">{description}</p>
        <span className="mt-1 rounded-full bg-muted px-3 py-1 text-xs font-medium text-muted-foreground">{step}</span>
      </CardContent>
    </Card>
  );
}
