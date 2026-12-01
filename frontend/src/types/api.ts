// Shapes returned by the Perl API (backend/lib/StockFlow). Keep in sync.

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

/** Money values are decimal strings ("42990.00"), never floats. */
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
