import { Badge } from "@/components/ui/badge";
import type { PartnerType } from "@/types/api";

export const PARTNER_TYPE_LABELS: Record<PartnerType, string> = {
  customer: "Vevő",
  supplier: "Beszállító",
  both: "Vevő és beszállító",
};

export function PartnerTypeBadge({ type }: { type: PartnerType }) {
  return <Badge variant="outline">{PARTNER_TYPE_LABELS[type]}</Badge>;
}
