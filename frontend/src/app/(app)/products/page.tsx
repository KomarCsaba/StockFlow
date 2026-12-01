import { Suspense } from "react";

import { ProductsPage } from "@/components/products/products-page";
import { Skeleton } from "@/components/ui/skeleton";

export const metadata = { title: "Termékek" };

export default function Page() {
  // Reads ?q= from the URL (global search), so it renders behind Suspense.
  return (
    <Suspense fallback={<Skeleton className="h-96" />}>
      <ProductsPage />
    </Suspense>
  );
}
