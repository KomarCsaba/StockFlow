import { Boxes } from "lucide-react";

export function Logo() {
  return (
    <div className="flex items-center gap-2.5">
      <div className="flex size-8 items-center justify-center rounded-lg bg-primary text-primary-foreground shadow-sm">
        <Boxes className="size-4.5" />
      </div>
      <span className="text-base font-semibold tracking-tight">StockFlow</span>
    </div>
  );
}
