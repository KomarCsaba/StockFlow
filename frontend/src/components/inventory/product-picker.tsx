"use client";

import { Search } from "lucide-react";
import { useId, useState } from "react";

import { Input } from "@/components/ui/input";
import { useApi, useDebounced } from "@/hooks/use-api";
import { cn } from "@/lib/utils";
import type { Paginated, Product } from "@/types/api";

export interface PickedProduct {
  id: number;
  sku: string;
  name: string;
  unit: string;
  sale_price: string;
}

/** Gépelés közbeni termékkereső (csak aktív termékek), billentyűzettel is kezelhető. */
export function ProductPicker({
  value,
  onChange,
  invalid,
  id,
}: {
  value: PickedProduct | null;
  onChange: (p: PickedProduct | null) => void;
  invalid?: boolean;
  id?: string;
}) {
  const listId = useId();
  const [text, setText] = useState("");
  const [open, setOpen] = useState(false);
  const [active, setActive] = useState(0);
  const q = useDebounced(text.trim(), 200);
  const results = useApi<Paginated<Product>>(open && q ? `/products?per_page=8&q=${encodeURIComponent(q)}` : null);
  const items = open && q ? (results.data?.data ?? []) : [];

  function pick(p: Product) {
    onChange({ id: p.id, sku: p.sku, name: p.name, unit: p.unit, sale_price: p.sale_price });
    setText("");
    setOpen(false);
  }

  if (value) {
    return (
      <button
        type="button"
        id={id}
        onClick={() => onChange(null)}
        className="flex h-9 w-full items-center gap-2 truncate rounded-md border border-input px-3 text-left text-sm shadow-xs hover:bg-accent focus-visible:ring-[3px] focus-visible:ring-ring/50 focus-visible:outline-none"
        title="Kattints a termék cseréjéhez"
      >
        <span className="font-mono text-xs text-muted-foreground">{value.sku}</span>
        <span className="truncate">{value.name}</span>
      </button>
    );
  }

  return (
    <div className="relative">
      <Search className="pointer-events-none absolute top-1/2 left-2.5 size-4 -translate-y-1/2 text-muted-foreground" />
      <Input
        id={id}
        value={text}
        placeholder="Cikkszám vagy név…"
        className="pl-8"
        role="combobox"
        aria-expanded={items.length > 0}
        aria-controls={listId}
        aria-invalid={invalid || undefined}
        autoComplete="off"
        onChange={(e) => {
          setText(e.target.value);
          setOpen(true);
          setActive(0);
        }}
        onBlur={() => setTimeout(() => setOpen(false), 150)}
        onKeyDown={(e) => {
          if (!items.length) return;
          if (e.key === "ArrowDown") {
            e.preventDefault();
            setActive((a) => Math.min(a + 1, items.length - 1));
          } else if (e.key === "ArrowUp") {
            e.preventDefault();
            setActive((a) => Math.max(a - 1, 0));
          } else if (e.key === "Enter") {
            e.preventDefault();
            pick(items[active]);
          } else if (e.key === "Escape") {
            setOpen(false);
          }
        }}
      />
      {items.length > 0 && (
        <ul
          id={listId}
          role="listbox"
          className="absolute z-50 mt-1 max-h-64 w-full overflow-y-auto rounded-md border bg-popover p-1 text-sm shadow-md"
        >
          {items.map((p, i) => (
            <li
              key={p.id}
              role="option"
              aria-selected={i === active}
              onMouseDown={(e) => {
                e.preventDefault();
                pick(p);
              }}
              onMouseEnter={() => setActive(i)}
              className={cn(
                "flex cursor-pointer items-center justify-between gap-2 rounded-sm px-2 py-1.5",
                i === active && "bg-accent text-accent-foreground",
              )}
            >
              <span className="truncate">
                <span className="mr-2 font-mono text-xs text-muted-foreground">{p.sku}</span>
                {p.name}
              </span>
              <span className="shrink-0 text-xs text-muted-foreground">{p.quantity_available} szabad</span>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
