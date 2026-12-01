-- 004: vevői rendelések, rendeléstételek és készletfoglalások
CREATE SEQUENCE sales_order_number_seq;

CREATE TABLE sales_orders (
    id            BIGSERIAL PRIMARY KEY,
    order_number  TEXT          NOT NULL,
    customer_id   BIGINT        NOT NULL REFERENCES partners (id) ON DELETE RESTRICT,
    warehouse_id  BIGINT        NOT NULL REFERENCES warehouses (id) ON DELETE RESTRICT,
    status        TEXT          NOT NULL DEFAULT 'draft'
                  CHECK (status IN ('draft', 'confirmed', 'fulfilling', 'fulfilled', 'cancelled')),
    notes         TEXT,
    total_amount  NUMERIC(14,2) NOT NULL DEFAULT 0 CHECK (total_amount >= 0),
    created_by    BIGINT        NOT NULL REFERENCES users (id) ON DELETE RESTRICT,
    confirmed_at  TIMESTAMPTZ,
    fulfilled_at  TIMESTAMPTZ,
    cancelled_at  TIMESTAMPTZ,
    created_at    TIMESTAMPTZ   NOT NULL DEFAULT now(),
    updated_at    TIMESTAMPTZ   NOT NULL DEFAULT now(),
    CONSTRAINT sales_orders_number_format CHECK (order_number ~ '^ORD-[0-9]{4}-[0-9]{3,}$'),
    CONSTRAINT sales_orders_fulfilled_ts CHECK ((status = 'fulfilled') = (fulfilled_at IS NOT NULL)),
    CONSTRAINT sales_orders_cancelled_ts CHECK ((status = 'cancelled') = (cancelled_at IS NOT NULL))
);
CREATE UNIQUE INDEX sales_orders_number_uq ON sales_orders (order_number);
CREATE INDEX sales_orders_customer_idx ON sales_orders (customer_id);
CREATE INDEX sales_orders_status_idx   ON sales_orders (status, created_at DESC);

CREATE TRIGGER sales_orders_set_updated_at
    BEFORE UPDATE ON sales_orders
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE sales_order_items (
    id          BIGSERIAL PRIMARY KEY,
    order_id    BIGINT        NOT NULL REFERENCES sales_orders (id) ON DELETE CASCADE,
    product_id  BIGINT        NOT NULL REFERENCES products (id) ON DELETE RESTRICT,
    quantity    INTEGER       NOT NULL CHECK (quantity > 0),
    unit_price  NUMERIC(14,2) NOT NULL CHECK (unit_price >= 0),
    line_total  NUMERIC(14,2) GENERATED ALWAYS AS (quantity * unit_price) STORED,
    CONSTRAINT sales_order_items_product_once UNIQUE (order_id, product_id)
);
CREATE INDEX sales_order_items_product_idx ON sales_order_items (product_id);

CREATE TABLE stock_reservations (
    id             BIGSERIAL PRIMARY KEY,
    order_id       BIGINT      NOT NULL REFERENCES sales_orders (id) ON DELETE RESTRICT,
    order_item_id  BIGINT      NOT NULL REFERENCES sales_order_items (id) ON DELETE RESTRICT,
    product_id     BIGINT      NOT NULL,
    warehouse_id   BIGINT      NOT NULL,
    quantity       INTEGER     NOT NULL CHECK (quantity > 0),
    status         TEXT        NOT NULL DEFAULT 'active'
                   CHECK (status IN ('active', 'released', 'consumed')),
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    closed_at      TIMESTAMPTZ,
    FOREIGN KEY (product_id, warehouse_id)
        REFERENCES stock_balances (product_id, warehouse_id) ON DELETE RESTRICT,
    CONSTRAINT stock_reservations_closed_ts CHECK ((status = 'active') = (closed_at IS NULL))
);
-- Egy rendeléstételnek egyszerre legfeljebb egy aktív foglalása lehet.
CREATE UNIQUE INDEX stock_reservations_active_item_uq
    ON stock_reservations (order_item_id) WHERE status = 'active';
CREATE INDEX stock_reservations_balance_idx
    ON stock_reservations (product_id, warehouse_id) WHERE status = 'active';
