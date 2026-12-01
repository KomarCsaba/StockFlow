import { Suspense } from "react";

import { ProductsPage } from "@/components/products/products-page";
import { Skeleton } from "@/components/ui/skeleton";

export const metadata = { title: "Termékek" };

export default function Page() {
  // Az URL ?q= paraméterét olvassa (globális keresés), ezért Suspense mögött renderelődik.
  return (
    <Suspense fallback={<Skeleton className="h-96" />}>
      <ProductsPage />
    </Suspense>
  );
}
