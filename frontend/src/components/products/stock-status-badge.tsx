import { Badge } from "@/components/ui/badge";
import type { Product } from "@/types/api";

export function StockStatusBadge({ product }: { product: Pick<Product, "stock_status" | "is_archived"> }) {
  if (product.is_archived) return <Badge variant="secondary">Archivált</Badge>;
  switch (product.stock_status) {
    case "out_of_stock":
      return <Badge variant="destructive">Elfogyott</Badge>;
    case "low":
      return <Badge variant="warning">Alacsony</Badge>;
    default:
      return <Badge variant="success">Elérhető</Badge>;
  }
}
