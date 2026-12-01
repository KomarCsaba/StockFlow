"use client";

import { Loader2 } from "lucide-react";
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
import { Textarea } from "@/components/ui/textarea";
import { api } from "@/lib/api/client";
import { errorMessage, fieldErrors } from "@/lib/api/errors";
import type { Category, ProductDetail } from "@/types/api";

const NO_CATEGORY = "none";

interface Props {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  categories: Category[];
  /** A szerkesztendő termék; ha hiányzik, új termék jön létre. */
  product?: ProductDetail | null;
  onSaved: (product: ProductDetail) => void;
}

export function ProductFormDialog({ open, onOpenChange, categories, product, onSaved }: Props) {
  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="sm:max-w-xl">
        {/* A key miatt az űrlap alaphelyzetbe áll, amikor másik termék nyílik meg. */}
        <ProductForm
          key={product?.id ?? "new"}
          categories={categories}
          product={product}
          onCancel={() => onOpenChange(false)}
          onSaved={onSaved}
        />
      </DialogContent>
    </Dialog>
  );
}

function ProductForm({
  categories,
  product,
  onCancel,
  onSaved,
}: Omit<Props, "open" | "onOpenChange"> & { onCancel: () => void }) {
  const editing = Boolean(product);
  const [categoryId, setCategoryId] = useState(product?.category_id ? String(product.category_id) : NO_CATEGORY);
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [formError, setFormError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);

  async function onSubmit(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    const body: Record<string, unknown> = {
      name: f.get("name"),
      description: f.get("description"),
      unit: f.get("unit"),
      purchase_price: String(f.get("purchase_price") ?? "").replace(",", "."),
      sale_price: String(f.get("sale_price") ?? "").replace(",", "."),
      reorder_level: f.get("reorder_level"),
      category_id: categoryId === NO_CATEGORY ? null : Number(categoryId),
    };
    if (!product?.has_history) body.sku = f.get("sku");

    setSaving(true);
    setErrors({});
    setFormError(null);
    try {
      const res = product
        ? await api.patch<{ data: ProductDetail }>(`/products/${product.id}`, body)
        : await api.post<{ data: ProductDetail }>("/products", body);
      toast.success(product ? "Termék mentve." : "Termék létrehozva.");
      onSaved(res.data);
    } catch (err) {
      const fe = fieldErrors(err);
      setErrors(fe);
      if (Object.keys(fe).length === 0) setFormError(errorMessage(err));
    } finally {
      setSaving(false);
    }
  }

  const field = (name: string) => ({
    id: `product-${name}`,
    name,
    "aria-invalid": Boolean(errors[name]) || undefined,
    "aria-describedby": errors[name] ? `product-${name}-error` : undefined,
  });
  const error = (name: string) =>
    errors[name] ? (
      <p id={`product-${name}-error`} className="text-xs text-destructive">
        {errors[name]}
      </p>
    ) : null;

  return (
    <form onSubmit={onSubmit} noValidate className="flex flex-col gap-5">
      <DialogHeader>
        <DialogTitle>{editing ? "Termék szerkesztése" : "Új termék"}</DialogTitle>
        <DialogDescription>
          {editing ? `${product!.sku} · ${product!.name}` : "A cikkszám egyedi, nagybetűs azonosító, pl. MON-001."}
        </DialogDescription>
      </DialogHeader>

      <div className="grid gap-4 sm:grid-cols-[10rem_1fr]">
        <div className="flex flex-col gap-2">
          <Label htmlFor="product-sku">Cikkszám</Label>
          <Input
            {...field("sku")}
            defaultValue={product?.sku}
            disabled={product?.has_history}
            className="font-mono uppercase"
            autoFocus={!editing}
            required
          />
          {product?.has_history && (
            <p className="text-xs text-muted-foreground">Mozgás vagy rendelés hivatkozik rá, nem módosítható.</p>
          )}
          {error("sku")}
        </div>
        <div className="flex flex-col gap-2">
          <Label htmlFor="product-name">Megnevezés</Label>
          <Input {...field("name")} defaultValue={product?.name} autoFocus={editing} required />
          {error("name")}
        </div>
      </div>

      <div className="grid gap-4 sm:grid-cols-[1fr_7rem]">
        <div className="flex flex-col gap-2">
          <Label htmlFor="product-category">Kategória</Label>
          <Select value={categoryId} onValueChange={setCategoryId}>
            <SelectTrigger id="product-category" className="w-full" aria-invalid={Boolean(errors.category_id) || undefined}>
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              <SelectItem value={NO_CATEGORY}>Nincs kategória</SelectItem>
              {categories.map((c) => (
                <SelectItem key={c.id} value={String(c.id)}>
                  {c.name}
                </SelectItem>
              ))}
            </SelectContent>
          </Select>
          {error("category_id")}
        </div>
        <div className="flex flex-col gap-2">
          <Label htmlFor="product-unit">Egység</Label>
          <Input {...field("unit")} defaultValue={product?.unit ?? "db"} />
          {error("unit")}
        </div>
      </div>

      <div className="grid gap-4 sm:grid-cols-3">
        <div className="flex flex-col gap-2">
          <Label htmlFor="product-purchase_price">Beszerzési ár (Ft)</Label>
          <Input {...field("purchase_price")} inputMode="decimal" defaultValue={product ? Number(product.purchase_price) : ""} />
          {error("purchase_price")}
        </div>
        <div className="flex flex-col gap-2">
          <Label htmlFor="product-sale_price">Eladási ár (Ft)</Label>
          <Input {...field("sale_price")} inputMode="decimal" defaultValue={product ? Number(product.sale_price) : ""} />
          {error("sale_price")}
        </div>
        <div className="flex flex-col gap-2">
          <Label htmlFor="product-reorder_level">Minimum készlet</Label>
          <Input {...field("reorder_level")} inputMode="numeric" defaultValue={product?.reorder_level ?? 0} />
          {error("reorder_level")}
        </div>
      </div>

      <div className="flex flex-col gap-2">
        <Label htmlFor="product-description">Leírás</Label>
        <Textarea {...field("description")} defaultValue={product?.description ?? ""} rows={3} />
        {error("description")}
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
          {editing ? "Mentés" : "Létrehozás"}
        </Button>
      </DialogFooter>
    </form>
  );
}
