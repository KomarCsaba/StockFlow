import type { LucideIcon } from "lucide-react";

import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import { TableCell, TableRow } from "@/components/ui/table";

export function SkeletonRows({ rows = 8, cols }: { rows?: number; cols: number }) {
  return Array.from({ length: rows }).map((_, i) => (
    <TableRow key={i}>
      {Array.from({ length: cols }).map((__, j) => (
        <TableCell key={j}>
          <Skeleton className="h-5 w-full" />
        </TableCell>
      ))}
    </TableRow>
  ));
}

export function ErrorRow({ cols, message, onRetry }: { cols: number; message: string; onRetry: () => void }) {
  return (
    <TableRow className="hover:bg-transparent">
      <TableCell colSpan={cols} className="py-12 text-center">
        <p className="text-sm whitespace-normal text-destructive">{message}</p>
        <Button variant="outline" size="sm" className="mt-3" onClick={onRetry}>
          Újrapróbálás
        </Button>
      </TableCell>
    </TableRow>
  );
}

export function EmptyRow({
  cols,
  icon: Icon,
  title,
  hint,
}: {
  cols: number;
  icon: LucideIcon;
  title: string;
  hint: string;
}) {
  return (
    <TableRow className="hover:bg-transparent">
      <TableCell colSpan={cols} className="py-16 text-center">
        <Icon className="mx-auto size-8 text-muted-foreground" />
        <p className="mt-3 font-medium">{title}</p>
        <p className="mt-1 text-sm whitespace-normal text-muted-foreground">{hint}</p>
      </TableCell>
    </TableRow>
  );
}
