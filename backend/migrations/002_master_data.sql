-- 002: master data (categories, products, partners, warehouses)
CREATE TABLE categories (
    id           BIGSERIAL PRIMARY KEY,
    name         TEXT        NOT NULL,
    description  TEXT,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT categories_name_not_blank CHECK (btrim(name) <> '')
);
CREATE UNIQUE INDEX categories_name_lower_uq ON categories (lower(name));

CREATE TABLE products (
    id              BIGSERIAL PRIMARY KEY,
    sku             TEXT          NOT NULL,
    name            TEXT          NOT NULL,
    description     TEXT,
    category_id     BIGINT        REFERENCES categories (id) ON DELETE RESTRICT,
    unit            TEXT          NOT NULL DEFAULT 'db',
    purchase_price  NUMERIC(14,2) NOT NULL DEFAULT 0 CHECK (purchase_price >= 0),
    sale_price      NUMERIC(14,2) NOT NULL DEFAULT 0 CHECK (sale_price >= 0),
    reorder_level   INTEGER       NOT NULL DEFAULT 0 CHECK (reorder_level >= 0),
    is_archived     BOOLEAN       NOT NULL DEFAULT FALSE,
    archived_at     TIMESTAMPTZ,
    created_at      TIMESTAMPTZ   NOT NULL DEFAULT now(),
    updated_at      TIMESTAMPTZ   NOT NULL DEFAULT now(),
    CONSTRAINT products_sku_format CHECK (sku ~ '^[A-Z0-9][A-Z0-9-]{1,31}$'),
    CONSTRAINT products_name_not_blank CHECK (btrim(name) <> ''),
    CONSTRAINT products_archived_consistent
        CHECK ((is_archived AND archived_at IS NOT NULL)
            OR (NOT is_archived AND archived_at IS NULL))
);
CREATE UNIQUE INDEX products_sku_uq ON products (sku);
CREATE INDEX products_category_idx ON products (category_id);
CREATE INDEX products_active_name_idx ON products (lower(name)) WHERE NOT is_archived;

CREATE TRIGGER products_set_updated_at
    BEFORE UPDATE ON products
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE partners (
    id             BIGSERIAL PRIMARY KEY,
    partner_type   TEXT        NOT NULL
                   CHECK (partner_type IN ('customer', 'supplier', 'both')),
    name           TEXT        NOT NULL,
    tax_number     TEXT,
    email          TEXT,
    phone          TEXT,
    contact_name   TEXT,
    postal_code    TEXT,
    city           TEXT,
    address_line   TEXT,
    country_code   CHAR(2)     NOT NULL DEFAULT 'HU',
    notes          TEXT,
    is_archived    BOOLEAN     NOT NULL DEFAULT FALSE,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT partners_name_not_blank CHECK (btrim(name) <> '')
);
CREATE UNIQUE INDEX partners_tax_number_uq ON partners (tax_number) WHERE tax_number IS NOT NULL;
CREATE INDEX partners_type_idx ON partners (partner_type) WHERE NOT is_archived;

CREATE TRIGGER partners_set_updated_at
    BEFORE UPDATE ON partners
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE warehouses (
    id          BIGSERIAL PRIMARY KEY,
    code        TEXT        NOT NULL,
    name        TEXT        NOT NULL,
    city        TEXT        NOT NULL,
    is_active   BOOLEAN     NOT NULL DEFAULT TRUE,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT warehouses_code_format CHECK (code ~ '^[A-Z0-9-]{2,16}$')
);
CREATE UNIQUE INDEX warehouses_code_uq ON warehouses (code);
