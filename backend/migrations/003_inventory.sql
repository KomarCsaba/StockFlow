-- 003: készlet (aktuális egyenlegek + módosíthatatlan mozgásnapló)

-- (termék, raktár) páronként egy sor. Foglaláskor, kiadáskor és átvezetéskor
-- ezt a sort zároljuk SELECT ... FOR UPDATE-tel.
CREATE TABLE stock_balances (
    product_id         BIGINT      NOT NULL REFERENCES products (id) ON DELETE RESTRICT,
    warehouse_id       BIGINT      NOT NULL REFERENCES warehouses (id) ON DELETE RESTRICT,
    quantity_on_hand   INTEGER     NOT NULL DEFAULT 0 CHECK (quantity_on_hand >= 0),
    quantity_reserved  INTEGER     NOT NULL DEFAULT 0 CHECK (quantity_reserved >= 0),
    updated_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (product_id, warehouse_id),
    -- Utolsó védelmi vonal: maga az adatbázis utasítja el a túlfoglalást.
    CONSTRAINT stock_balances_reserved_le_on_hand
        CHECK (quantity_reserved <= quantity_on_hand)
);
CREATE INDEX stock_balances_warehouse_idx ON stock_balances (warehouse_id);

CREATE TRIGGER stock_balances_set_updated_at
    BEFORE UPDATE ON stock_balances
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- A fizikai készletváltozások csak bővíthető naplója. A quantity előjeles:
-- pozitív = beérkezés, negatív = kiadás.
CREATE TABLE stock_movements (
    id                    BIGSERIAL PRIMARY KEY,
    product_id            BIGINT      NOT NULL REFERENCES products (id) ON DELETE RESTRICT,
    warehouse_id          BIGINT      NOT NULL REFERENCES warehouses (id) ON DELETE RESTRICT,
    movement_type         TEXT        NOT NULL
                          CHECK (movement_type IN
                              ('receipt', 'issue', 'transfer_out', 'transfer_in', 'correction')),
    quantity              INTEGER     NOT NULL CHECK (quantity <> 0),
    reason                TEXT        NOT NULL,
    reference_type        TEXT,
    reference_id          BIGINT,
    -- Az átvezetés két lába (kimenő és bejövő mozgás) ugyanazt a csoportazonosítót kapja.
    transfer_group        UUID,
    corrects_movement_id  BIGINT      REFERENCES stock_movements (id) ON DELETE RESTRICT,
    created_by            BIGINT      NOT NULL REFERENCES users (id) ON DELETE RESTRICT,
    created_at            TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT stock_movements_reason_not_blank CHECK (btrim(reason) <> ''),
    CONSTRAINT stock_movements_sign_matches_type CHECK (
           (movement_type IN ('receipt', 'transfer_in')  AND quantity > 0)
        OR (movement_type IN ('issue', 'transfer_out')   AND quantity < 0)
        OR (movement_type = 'correction')
    ),
    CONSTRAINT stock_movements_transfer_has_group CHECK (
        (movement_type IN ('transfer_out', 'transfer_in')) = (transfer_group IS NOT NULL)
    ),
    CONSTRAINT stock_movements_correction_has_target CHECK (
        (movement_type = 'correction') = (corrects_movement_id IS NOT NULL)
    )
);
CREATE INDEX stock_movements_product_idx   ON stock_movements (product_id, created_at DESC);
CREATE INDEX stock_movements_warehouse_idx ON stock_movements (warehouse_id, created_at DESC);
CREATE INDEX stock_movements_reference_idx ON stock_movements (reference_type, reference_id)
    WHERE reference_type IS NOT NULL;

-- A napló sorai soha nem módosíthatók és nem törölhetők; a hibát külön
-- 'correction' mozgással javítjuk. Ezt a trigger adatbázisszinten kikényszeríti.
CREATE FUNCTION stock_movements_forbid_change() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION 'stock_movements is append-only (% not allowed)', TG_OP
        USING ERRCODE = 'restrict_violation';
END;
$$;

CREATE TRIGGER stock_movements_immutable
    BEFORE UPDATE OR DELETE ON stock_movements
    FOR EACH ROW EXECUTE FUNCTION stock_movements_forbid_change();
