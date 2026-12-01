import { Badge } from "@/components/ui/badge";
import type { OrderStatus } from "@/types/api";

export const ORDER_STATUS_LABELS: Record<OrderStatus, string> = {
  draft: "Piszkozat",
  confirmed: "Visszaigazolt",
  fulfilling: "Teljesítés alatt",
  fulfilled: "Teljesített",
  cancelled: "Visszavont",
};

const VARIANTS: Record<OrderStatus, "secondary" | "default" | "warning" | "success" | "destructive"> = {
  draft: "secondary",
  confirmed: "default",
  fulfilling: "warning",
  fulfilled: "success",
  cancelled: "destructive",
};

export function OrderStatusBadge({ status }: { status: OrderStatus }) {
  return <Badge variant={VARIANTS[status]}>{ORDER_STATUS_LABELS[status]}</Badge>;
}
