import { ChevronLeft, ChevronRight } from "lucide-react";

import { Button } from "@/components/ui/button";

export function TablePagination({
  page,
  perPage,
  total,
  noun,
  onPage,
}: {
  page: number;
  perPage: number;
  total: number;
  noun: string;
  onPage: (page: number) => void;
}) {
  const pages = Math.max(1, Math.ceil(total / perPage));
  return (
    <div className="flex items-center justify-between gap-2 border-t px-4 py-3 text-sm text-muted-foreground">
      <span aria-live="polite">
        {total === 0
          ? `0 ${noun}`
          : `${(page - 1) * perPage + 1}–${Math.min(page * perPage, total)} / ${total} ${noun}`}
      </span>
      <div className="flex items-center gap-2">
        <span className="hidden sm:inline">
          {page}. oldal / {pages}
        </span>
        <Button
          variant="outline"
          size="icon"
          className="size-8"
          disabled={page <= 1}
          onClick={() => onPage(page - 1)}
          aria-label="Előző oldal"
        >
          <ChevronLeft />
        </Button>
        <Button
          variant="outline"
          size="icon"
          className="size-8"
          disabled={page >= pages}
          onClick={() => onPage(page + 1)}
          aria-label="Következő oldal"
        >
          <ChevronRight />
        </Button>
      </div>
    </div>
  );
}
