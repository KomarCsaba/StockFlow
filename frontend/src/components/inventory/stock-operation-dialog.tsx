"use client";

import { Loader2, Plus, Trash2 } from "lucide-react";
import { useState } from "react";
import { toast } from "sonner";

import { Button } from "@/components/ui/button";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { useApi } from "@/hooks/use-api";
import { api, ApiError } from "@/lib/api/client";
import { errorMessage, fieldErrors } from "@/lib/api/errors";
import type { Paginated, Partner, Warehouse } from "@/types/api";

import { ProductPicker, type PickedProduct } from "./product-picker";

export type StockOperation = "receipt" | "transfer";

interface Line {
  key: number;
  product: PickedProduct | null;
  quantity: string;
}

interface Props {
  operation: StockOperation | null;
  warehouses: Warehouse[];
  defaultWarehouseId?: number;
  onOpenChange: (open: boolean) => void;
  onDone: () => void;
}

export function StockOperationDialog({ operation, warehouses, defaultWarehouseId, onOpenChange, onDone }: Props) {
  return (
    <Dialog open={operation !== null} onOpenChange={onOpenChange}>
      <DialogContent className="sm:max-w-2xl">
        {operation && (
          <StockOperationForm
            key={`${operation}-${defaultWarehouseId}`}
            operation={operation}
            warehouses={warehouses.filter((w) => w.is_active)}
            defaultWarehouseId={defaultWarehouseId}
            onCancel={() => onOpenChange(false)}
            onDone={onDone}
          />
        )}
      </DialogContent>
    </Dialog>
  );
}

const NONE = "none";
let nextKey = 1;
const emptyLine = (): Line => ({ key: nextKey++, product: null, quantity: "" });

function StockOperationForm({
  operation,
  warehouses,
  defaultWarehouseId,
  onCancel,
  onDone,
}: Omit<Props, "operation" | "onOpenChange"> & { operation: StockOperation; onCancel: () => void }) {
  const receipt = operation === "receipt";
  const [from, setFrom] = useState(String(defaultWarehouseId ?? warehouses[0]?.id ?? ""));
  const [to, setTo] = useState(() => String(warehouses.find((w) => w.id !== Number(from))?.id ?? ""));
  const [supplier, setSupplier] = useState(NONE);
  const [reference, setReference] = useState("");
  const [reason, setReason] = useState("");
  const [lines, setLines] = useState<Line[]>([emptyLine()]);
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [formError, setFormError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);

  const suppliers = useApi<Paginated<Partner>>(receipt ? "/partners?type=supplier&per_page=100" : null);

  const update = (key: number, patch: Partial<Line>) =>
    setLines((ls) => ls.map((l) => (l.key === key ? { ...l, ...patch } : l)));

  async function onSubmit(e: React.FormEvent) {
    e.preventDefault();
    const payloadLines = lines.map((l) => ({ product_id: l.product?.id ?? null, quantity: l.quantity.trim() }));
    const body = receipt
      ? {
          warehouse_id: Number(from),
          supplier_id: supplier === NONE ? null : Number(supplier),
          reference,
          reason,
          lines: payloadLines,
        }
      : { from_warehouse_id: Number(from), to_warehouse_id: Number(to), reason, lines: payloadLines };

    setSaving(true);
    setErrors({});
    setFormError(null);
    try {
      await api.post(receipt ? "/stock/receipts" : "/stock/transfers", body);
      toast.success(receipt ? "Bevételezés rögzítve." : "Áthelyezés rögzítve.");
      onDone();
    } catch (err) {
      if (err instanceof ApiError && err.code === "insufficient_stock") {
        const short = (err.details as unknown as { lines?: { sku: string; requested: number; available: number }[] })?.lines ?? [];
        setFormError(
          "Nincs elég szabad készlet a forrásraktárban: " +
            short.map((s) => `${s.sku} (kért: ${s.requested}, szabad: ${s.available})`).join(", ") +
            ".",
        );
      } else {
        const fe = fieldErrors(err);
        setErrors(fe);
        if (Object.keys(fe).length === 0) setFormError(errorMessage(err));
        else if (fe.lines) setFormError("Adj meg legalább egy tételt.");
      }
    } finally {
      setSaving(false);
    }
  }

  const err = (k: string) => errors[k] && <p className="text-xs text-destructive">{errors[k]}</p>;
  const warehouseSelect = (id: string, label: string, value: string, set: (v: string) => void, errKey: string) => (
    <div className="flex flex-col gap-2">
      <Label htmlFor={id}>{label}</Label>
      <Select value={value} onValueChange={set}>
        <SelectTrigger id={id} className="w-full" aria-invalid={Boolean(errors[errKey]) || undefined}>
          <SelectValue />
        </SelectTrigger>
        <SelectContent>
          {warehouses.map((w) => (
            <SelectItem key={w.id} value={String(w.id)}>
              {w.name}
            </SelectItem>
          ))}
        </SelectContent>
      </Select>
      {err(errKey)}
    </div>
  );

  return (
    <form onSubmit={onSubmit} noValidate className="flex flex-col gap-5">
      <DialogHeader>
        <DialogTitle>{receipt ? "Bevételezés" : "Raktárközi áthelyezés"}</DialogTitle>
        <DialogDescription>
          {receipt
            ? "Beérkező áru rögzítése. A készlet és a mozgásnapló egy tranzakcióban frissül."
            : "Csak szabad (nem foglalt) készlet helyezhető át. Mindkét raktár egy tranzakcióban változik."}
        </DialogDescription>
      </DialogHeader>

      {receipt ? (
        <div className="grid gap-4 sm:grid-cols-2">
          {warehouseSelect("op-warehouse", "Raktár", from, setFrom, "warehouse_id")}
          <div className="flex flex-col gap-2">
            <Label htmlFor="op-supplier">Beszállító</Label>
            <Select value={supplier} onValueChange={setSupplier}>
              <SelectTrigger id="op-supplier" className="w-full" aria-invalid={Boolean(errors.supplier_id) || undefined}>
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                <SelectItem value={NONE}>Nincs megadva</SelectItem>
                {suppliers.data?.data.map((s) => (
                  <SelectItem key={s.id} value={String(s.id)}>
                    {s.name}
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>
            {err("supplier_id")}
          </div>
          <div className="flex flex-col gap-2">
            <Label htmlFor="op-reference">Szállítólevél száma</Label>
            <Input id="op-reference" value={reference} onChange={(e) => setReference(e.target.value)} />
          </div>
          <div className="flex flex-col gap-2">
            <Label htmlFor="op-reason">Megjegyzés</Label>
            <Input id="op-reason" value={reason} onChange={(e) => setReason(e.target.value)} placeholder="Bevételezés" />
          </div>
        </div>
      ) : (
        <div className="grid gap-4 sm:grid-cols-2">
          {warehouseSelect("op-from", "Honnan", from, setFrom, "from_warehouse_id")}
          {warehouseSelect("op-to", "Hová", to, setTo, "to_warehouse_id")}
          <div className="flex flex-col gap-2 sm:col-span-2">
            <Label htmlFor="op-reason">Indoklás</Label>
            <Input id="op-reason" value={reason} onChange={(e) => setReason(e.target.value)} placeholder="pl. regionális hiány pótlása" />
          </div>
        </div>
      )}
      {errors.to_warehouse_id === undefined && to === from && !receipt && (
        <p className="text-xs text-muted-foreground">A forrás- és a célraktár nem lehet azonos.</p>
      )}

      <div className="flex flex-col gap-2">
        <div className="grid grid-cols-[1fr_7rem_2.25rem] gap-2 text-sm font-medium">
          <span>Termék</span>
          <span>Mennyiség</span>
        </div>
        {lines.map((line, i) => (
          <div key={line.key} className="grid grid-cols-[1fr_7rem_2.25rem] items-start gap-2">
            <div>
              <ProductPicker
                value={line.product}
                onChange={(product) => update(line.key, { product })}
                invalid={Boolean(errors[`lines.${i}.product_id`])}
                id={`op-line-${i}`}
              />
              {err(`lines.${i}.product_id`)}
            </div>
            <div>
              <Input
                inputMode="numeric"
                aria-label="Mennyiség"
                value={line.quantity}
                onChange={(e) => update(line.key, { quantity: e.target.value })}
                aria-invalid={Boolean(errors[`lines.${i}.quantity`]) || undefined}
              />
              {err(`lines.${i}.quantity`)}
            </div>
            <Button
              type="button"
              variant="ghost"
              size="icon"
              aria-label="Tétel törlése"
              disabled={lines.length === 1}
              onClick={() => setLines((ls) => ls.filter((l) => l.key !== line.key))}
            >
              <Trash2 />
            </Button>
          </div>
        ))}
        <Button type="button" variant="outline" size="sm" className="w-fit" onClick={() => setLines((ls) => [...ls, emptyLine()])}>
          <Plus /> Tétel hozzáadása
        </Button>
      </div>

      {formError && (
        <p role="alert" className="rounded-md bg-destructive/10 px-3 py-2 text-sm text-destructive">
          {formError}
        </p>
      )}

      <DialogFooter>
        <Button type="button" variant="outline" onClick={onCancel}>
          Mégse
        </Button>
        <Button type="submit" disabled={saving}>
          {saving && <Loader2 className="animate-spin" />}
          {receipt ? "Bevételezés rögzítése" : "Áthelyezés rögzítése"}
        </Button>
      </DialogFooter>
    </form>
  );
}
