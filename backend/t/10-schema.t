# Az adatbázisséma tesztje: a migrációk idempotensek, és a constraint-ek,
# triggerek akkor is megvédik az adatokat (pl. nincs túlfoglalás, a mozgásnapló
# nem módosítható), ha az alkalmazásréteget megkerülik.
use Test2::V0;
use experimental qw(signatures);
use Mojo::File qw(curfile);
use lib curfile->dirname->sibling('lib')->to_string, curfile->dirname->child('lib')->to_string;
use StockFlow::Test qw(test_db reset_database);
use StockFlow::Migrator;

my $db = reset_database(test_db());

subtest 'migrations are recorded and idempotent' => sub {
  my $m = StockFlow::Migrator->new(db => $db,
    directory => curfile->dirname->sibling('migrations')->to_string);
  is $m->pending, [], 'nothing pending after reset';
  is $m->migrate, [], 'second run applies nothing';

  my @tables = map { $_->{table_name} } @{$db->select_all(q{
    SELECT table_name FROM information_schema.tables
     WHERE table_schema = 'public' AND table_type = 'BASE TABLE' ORDER BY 1})};
  is \@tables, [qw(audit_events categories partners products sales_order_items sales_orders
    schema_migrations stock_balances stock_movements stock_reservations users warehouses)],
    'all core tables exist';
};

# Tesztadat
my $user = $db->select_value(q{INSERT INTO users (email, full_name, password_hash, role)
                               VALUES ('t@example.com', 'Teszt', 'x', 'staff') RETURNING id});
my $wh   = $db->select_value(q{INSERT INTO warehouses (code, name, city) VALUES ('BUD', 'Budapest', 'Budapest') RETURNING id});
my $prod = $db->select_value(q{INSERT INTO products (sku, name, sale_price) VALUES ('MON-001', 'Monitor', 100) RETURNING id});

sub fails_with ($sql, $state, $name, @bind) {
  my $ok = eval { $db->execute($sql, @bind); 1 };
  ok !$ok, $name;
  is $db->sqlstate, $state, "  sqlstate $state" unless $ok;
}

subtest 'stock_balances invariants' => sub {
  $db->execute('INSERT INTO stock_balances (product_id, warehouse_id, quantity_on_hand) VALUES (?, ?, 10)', $prod, $wh);
  fails_with('UPDATE stock_balances SET quantity_reserved = 11', '23514', 'cannot reserve more than on hand');
  fails_with('UPDATE stock_balances SET quantity_on_hand = -1',  '23514', 'on hand cannot go negative');
  ok lives { $db->execute('UPDATE stock_balances SET quantity_reserved = 10') }, 'reserving everything is fine';
};

subtest 'stock_movements is an append-only ledger' => sub {
  my $id = $db->select_value(q{INSERT INTO stock_movements (product_id, warehouse_id, movement_type, quantity, reason, created_by)
                               VALUES (?, ?, 'receipt', 5, 'test', ?) RETURNING id}, $prod, $wh, $user);
  fails_with('UPDATE stock_movements SET quantity = 6 WHERE id = ?', '23001', 'update is rejected', $id);
  fails_with('DELETE FROM stock_movements WHERE id = ?',             '23001', 'delete is rejected', $id);

  fails_with(q{INSERT INTO stock_movements (product_id, warehouse_id, movement_type, quantity, reason, created_by)
               VALUES (?, ?, 'receipt', -5, 'x', ?)}, '23514', 'receipt must be positive', $prod, $wh, $user);
  fails_with(q{INSERT INTO stock_movements (product_id, warehouse_id, movement_type, quantity, reason, created_by)
               VALUES (?, ?, 'transfer_out', -1, 'x', ?)}, '23514', 'transfer needs a group id', $prod, $wh, $user);
  fails_with(q{INSERT INTO stock_movements (product_id, warehouse_id, movement_type, quantity, reason, created_by)
               VALUES (?, ?, 'correction', -1, 'x', ?)}, '23514', 'correction needs a target', $prod, $wh, $user);
  ok lives {
    $db->execute(q{INSERT INTO stock_movements (product_id, warehouse_id, movement_type, quantity, reason, corrects_movement_id, created_by)
                   VALUES (?, ?, 'correction', -5, 'storno', ?, ?)}, $prod, $wh, $id, $user);
  }, 'correction referencing the original is accepted';
};

subtest 'referenced products cannot be physically deleted' => sub {
  fails_with('DELETE FROM products WHERE id = ?', '23503', 'FK keeps product with history', $prod);
};

subtest 'master data constraints' => sub {
  fails_with(q{INSERT INTO products (sku, name) VALUES ('mon-001', 'lower')}, '23514', 'SKU must be upper case');
  fails_with(q{INSERT INTO products (sku, name) VALUES ('MON-001', 'dup')},   '23505', 'SKU is unique');
  fails_with(q{INSERT INTO products (sku, name, is_archived) VALUES ('X-1', 'a', true)}, '23514',
    'archived product needs archived_at');
  fails_with(q{INSERT INTO users (email, full_name, password_hash) VALUES ('T@EXAMPLE.COM', 'Dup', 'x')},
    '23505', 'e-mail is unique case-insensitively');
  fails_with(q{INSERT INTO users (email, full_name, password_hash, role) VALUES ('r@example.com', 'R', 'x', 'root')},
    '23514', 'unknown role rejected');
};

subtest 'sales order constraints' => sub {
  my $customer = $db->select_value(q{INSERT INTO partners (partner_type, name) VALUES ('customer', 'Vevő Kft.') RETURNING id});
  fails_with(q{INSERT INTO sales_orders (order_number, customer_id, warehouse_id, created_by) VALUES ('X-1', ?, ?, ?)},
    '23514', 'order number format enforced', $customer, $wh, $user);
  fails_with(q{INSERT INTO sales_orders (order_number, customer_id, warehouse_id, created_by, status) VALUES ('ORD-2026-001', ?, ?, ?, 'fulfilled')},
    '23514', 'fulfilled order needs fulfilled_at', $customer, $wh, $user);

  my $order = $db->select_value(q{INSERT INTO sales_orders (order_number, customer_id, warehouse_id, created_by)
                                  VALUES ('ORD-2026-001', ?, ?, ?) RETURNING id}, $customer, $wh, $user);
  my $item = $db->select_one(q{INSERT INTO sales_order_items (order_id, product_id, quantity, unit_price)
                               VALUES (?, ?, 3, 42990) RETURNING id, line_total}, $order, $prod);
  is $item->{line_total}, '128970.00', 'line total is computed by the database';
  fails_with(q{INSERT INTO sales_order_items (order_id, product_id, quantity, unit_price) VALUES (?, ?, 0, 1)},
    '23514', 'quantity must be positive', $order, $prod);

  $db->execute(q{INSERT INTO stock_reservations (order_id, order_item_id, product_id, warehouse_id, quantity)
                 VALUES (?, ?, ?, ?, 3)}, $order, $item->{id}, $prod, $wh);
  fails_with(q{INSERT INTO stock_reservations (order_id, order_item_id, product_id, warehouse_id, quantity)
               VALUES (?, ?, ?, ?, 1)}, '23505', 'one active reservation per order line', $order, $item->{id}, $prod, $wh);
};

done_testing;
