// A Perl API (backend/lib/StockFlow) által visszaadott adatszerkezetek. Az API
// változásakor ezeket is frissíteni kell.

export type Role = "admin" | "staff" | "viewer";

export interface User {
  id: number;
  email: string;
  full_name: string;
  role: Role;
  is_active: boolean;
  last_login_at: string | null;
  created_at: string;
}

export interface ApiErrorBody {
  error: {
    code: string;
    message: string;
    details?: Record<string, string>;
  };
}

export interface HealthResponse {
  status: "ok" | "degraded";
  database: "ok" | "unavailable";
  version: string;
}

export interface Paginated<T> {
  data: T[];
  meta: { page: number; per_page: number; total: number };
}

export type StockStatus = "in_stock" | "low" | "out_of_stock";

export interface Category {
  id: number;
  name: string;
  description: string | null;
  active_product_count: number;
}

/** A pénzösszegek decimális stringek ("42990.00"), soha nem lebegőpontos számok. */
export interface Product {
  id: number;
  sku: string;
  name: string;
  description: string | null;
  category_id: number | null;
  category_name: string | null;
  unit: string;
  purchase_price: string;
  sale_price: string;
  reorder_level: number;
  is_archived: boolean;
  archived_at: string | null;
  created_at: string;
  updated_at: string;
  quantity_on_hand: number;
  quantity_reserved: number;
  quantity_available: number;
  stock_status: StockStatus;
}

export interface WarehouseStock {
  warehouse_id: number;
  warehouse_code: string;
  warehouse_name: string;
  quantity_on_hand: number;
  quantity_reserved: number;
  quantity_available: number;
}

export interface ProductDetail extends Product {
  stock: WarehouseStock[];
  has_history: boolean;
}

export type MovementType = "receipt" | "issue" | "transfer_out" | "transfer_in" | "correction";

export interface StockMovement {
  id: number;
  movement_type: MovementType;
  quantity: number;
  reason: string;
  reference_type: string | null;
  reference_id: number | null;
  corrects_movement_id: number | null;
  created_at: string;
  warehouse_code: string;
  warehouse_name: string;
  created_by_name: string;
  order_number: string | null;
}

export type PartnerType = "customer" | "supplier" | "both";
export type OrderStatus = "draft" | "confirmed" | "fulfilling" | "fulfilled" | "cancelled";

export interface Partner {
  id: number;
  partner_type: PartnerType;
  name: string;
  tax_number: string | null;
  email: string | null;
  phone: string | null;
  contact_name: string | null;
  postal_code: string | null;
  city: string | null;
  address_line: string | null;
  country_code: string;
  notes: string | null;
  is_archived: boolean;
  created_at: string;
  updated_at: string;
  order_count: number;
  open_order_count: number;
  revenue: string;
  last_order_at: string | null;
}

export interface PartnerOrderSummary {
  id: number;
  order_number: string;
  status: OrderStatus;
  total_amount: string;
  created_at: string;
  warehouse_code: string;
}

export interface PartnerDetail extends Partner {
  recent_orders: PartnerOrderSummary[];
  has_history: boolean;
}

export interface Warehouse {
  id: number;
  code: string;
  name: string;
  city: string;
  is_active: boolean;
  product_count: number;
  quantity_on_hand: number;
  quantity_reserved: number;
  stock_value: string;
}

export interface WarehouseStockRow {
  product_id: number;
  sku: string;
  name: string;
  unit: string;
  reorder_level: number;
  purchase_price: string;
  quantity_on_hand: number;
  quantity_reserved: number;
  quantity_available: number;
}

export interface JournalEntry {
  id: number;
  product_id: number;
  sku: string;
  product_name: string;
  warehouse_id: number;
  warehouse_code: string;
  warehouse_name: string;
  movement_type: MovementType;
  quantity: number;
  reason: string;
  reference_type: string | null;
  reference_id: number | null;
  transfer_group: string | null;
  corrects_movement_id: number | null;
  created_at: string;
  created_by_name: string;
  partner_name: string | null;
  order_number: string | null;
  corrected_quantity: number;
}

export type OrderAction = "update" | "confirm" | "start" | "fulfil" | "cancel" | "delete";

export interface Order {
  id: number;
  order_number: string;
  status: OrderStatus;
  customer_id: number;
  customer_name: string;
  warehouse_id: number;
  warehouse_code: string;
  warehouse_name: string;
  notes: string | null;
  total_amount: string;
  item_count: number;
  created_by_name: string;
  confirmed_at: string | null;
  fulfilled_at: string | null;
  cancelled_at: string | null;
  created_at: string;
  updated_at: string;
}

export interface OrderItem {
  id: number;
  product_id: number;
  sku: string;
  product_name: string;
  unit: string;
  product_archived: boolean;
  quantity: number;
  unit_price: string;
  line_total: string;
  /** A rendelés raktárának aktuális készlete, minden rendelésnél. */
  quantity_on_hand: number;
  quantity_reserved: number;
  /** A tétel aktív foglalása, amíg a rendelésnek van ilyen. */
  reserved_for_order: number | null;
}

export interface OrderEvent {
  id: number;
  event_type: string;
  payload: Record<string, unknown>;
  created_at: string;
  user_name: string | null;
}

export interface OrderDetail extends Order {
  items: OrderItem[];
  events: OrderEvent[];
  actions: OrderAction[];
}

export interface OrderList extends Paginated<Order> {
  meta: Paginated<Order>["meta"] & { status_counts: Record<OrderStatus, number> };
}

export interface SalesPoint {
  /** YYYY-MM-DD; havi bontásnál a hónap első napja. */
  date: string;
  revenue: string;
  orders: number;
}

export interface LowStockProduct {
  id: number;
  sku: string;
  name: string;
  unit: string;
  reorder_level: number;
  quantity_on_hand: number;
  quantity_reserved: number;
  quantity_available: number;
}

export interface Dashboard {
  period: { days: number; date_from: string; date_to: string };
  kpis: {
    active_products: number;
    new_this_month: number;
    stock_value: string;
    open_orders: { count: number; value: string; draft: number; confirmed: number; fulfilling: number };
    low_stock_count: number;
    revenue: string;
    /** Százalékos változás az azonos hosszúságú előző időszakhoz képest; null, ha nincs viszonyítási alap. */
    revenue_change: number | null;
    fulfilled_orders: number;
  };
  sales: SalesPoint[];
  recent_orders: (Pick<Order, "id" | "order_number" | "status" | "total_amount" | "created_at" | "customer_name" | "warehouse_code">)[];
  low_stock: LowStockProduct[];
}

export interface SalesTotals {
  revenue: string;
  orders: number;
  units: number;
  average_order: string;
}

export interface SalesReport {
  period: {
    date_from: string;
    date_to: string;
    days: number;
    bucket: "day" | "month";
    previous: { date_from: string; date_to: string };
  };
  totals: SalesTotals;
  previous: SalesTotals;
  change: Record<keyof SalesTotals, number | null>;
  series: SalesPoint[];
  top_products: { id: number; sku: string; name: string; quantity: number; revenue: string }[];
  top_customers: { id: number; name: string; orders: number; revenue: string }[];
  by_category: { name: string; quantity: number; revenue: string }[];
}

export interface InventoryReport {
  totals: { stock_value: string; quantity_on_hand: number; quantity_reserved: number };
  by_warehouse: { id: number; code: string; name: string; quantity_on_hand: number; quantity_reserved: number; stock_value: string }[];
  by_category: { name: string; quantity_on_hand: number; stock_value: string }[];
  low_stock: LowStockProduct[];
}
