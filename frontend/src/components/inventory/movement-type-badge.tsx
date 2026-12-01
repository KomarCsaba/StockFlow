import { Badge } from "@/components/ui/badge";
import type { MovementType } from "@/types/api";

export const MOVEMENT_LABELS: Record<MovementType, string> = {
  receipt: "Bevételezés",
  issue: "Kiadás",
  transfer_out: "Áthelyezés ki",
  transfer_in: "Áthelyezés be",
  correction: "Korrekció",
};

const VARIANTS: Record<MovementType, "success" | "secondary" | "outline" | "warning"> = {
  receipt: "success",
  issue: "secondary",
  transfer_out: "outline",
  transfer_in: "outline",
  correction: "warning",
};

export function MovementTypeBadge({ type }: { type: MovementType }) {
  return <Badge variant={VARIANTS[type]}>{MOVEMENT_LABELS[type]}</Badge>;
}
