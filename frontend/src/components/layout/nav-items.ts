import {
  ArrowLeftRight,
  ChartColumn,
  LayoutDashboard,
  Package,
  Settings,
  ShoppingCart,
  Users,
  Warehouse,
  type LucideIcon,
} from "lucide-react";

export interface NavItem {
  href: string;
  label: string;
  icon: LucideIcon;
}

export const NAV_ITEMS: NavItem[] = [
  { href: "/", label: "Dashboard", icon: LayoutDashboard },
  { href: "/products", label: "Termékek", icon: Package },
  { href: "/warehouses", label: "Raktárak", icon: Warehouse },
  { href: "/stock-movements", label: "Készletmozgások", icon: ArrowLeftRight },
  { href: "/orders", label: "Rendelések", icon: ShoppingCart },
  { href: "/partners", label: "Partnerek", icon: Users },
  { href: "/reports", label: "Kimutatások", icon: ChartColumn },
  { href: "/settings", label: "Beállítások", icon: Settings },
];

export function titleForPath(pathname: string): string {
  const match = NAV_ITEMS.filter((i) => i.href === "/" ? pathname === "/" : pathname.startsWith(i.href)).at(-1);
  return match?.label ?? "StockFlow";
}
