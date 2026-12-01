# Rendelések: állapotgép, foglalás, teljesítés, törlés, valamint párhuzamos
# folyamatokkal futó versenyhelyzet-tesztek (túlfoglalás, dupla teljesítés,
# egyszerre érkező teljesítés és törlés). Minden lépés után ellenőrizzük a
# készletinvariánsokat.
use Test2::V0;
use experimental qw(signatures);
use Mojo::File qw(curfile);
use lib curfile->dirname->sibling('lib')->to_string, curfile->dirname->child('lib')->to_string;
use POSIX ();
use StockFlow::Test qw(reset_database test_app login);
use StockFlow::Seed;
use StockFlow::Database;
use StockFlow::Repository::AuditRepository;
use StockFlow::Repository::OrderRepository;
use StockFlow::Repository::StockRepository;
use StockFlow::Service::OrderService;

my $db = reset_database();
StockFlow::Seed->new(db => $db)->run;
my $t = test_app();

my %pid = map { $_->{sku} => $_->{id} } @{$db->select_all('SELECT id, sku FROM products')};
my %wid = map { $_->{code} => $_->{id} } @{$db->select_all('SELECT id, code FROM warehouses')};
my $customer = $db->select_value(q{SELECT id FROM partners WHERE name = 'Tech Solutions Kft.'});
my $supplier = $db->select_value(q{SELECT id FROM partners WHERE partner_type = 'supplier' LIMIT 1});
my $staff    = $db->select_value(q{SELECT id FROM users WHERE role = 'staff'});

sub balance ($sku, $wh) {
  $db->select_one('SELECT quantity_on_hand AS on_hand, quantity_reserved AS reserved FROM stock_balances
                    WHERE product_id = ? AND warehouse_id = ?', $pid{$sku}, $wid{$wh})
    // {on_hand => 0, reserved => 0};
}

# A két invariáns, amelyet minden rendelési műveletnek meg kell őriznie.
sub consistent () {
  my $ledger = $db->select_value(q{
    SELECT count(*) FROM stock_balances b
      LEFT JOIN (SELECT product_id, warehouse_id, sum(quantity) q FROM stock_movements GROUP BY 1, 2) m
             USING (product_id, warehouse_id)
     WHERE b.quantity_on_hand <> COALESCE(m.q, 0)});
  my $reserved = $db->select_value(q{
    SELECT count(*) FROM stock_balances b
      LEFT JOIN (SELECT product_id, warehouse_id, sum(quantity) q FROM stock_reservations
                  WHERE status = 'active' GROUP BY 1, 2) r USING (product_id, warehouse_id)
     WHERE b.quantity_reserved <> COALESCE(r.q, 0)});
  return $ledger == 0 && $reserved == 0;
}

sub service ($d) {
  StockFlow::Service::OrderService->new(db => $d, orders => StockFlow::Repository::OrderRepository->new(db => $d),
    stock => StockFlow::Repository::StockRepository->new(db => $d),
    audit => StockFlow::Repository::AuditRepository->new(db => $d));
}

# Saját termék ismert készlettel, hogy a tesztek ne függjenek attól, mit
# foglalt le a seed.
my $category = $db->select_value('SELECT id FROM categories LIMIT 1');
sub fresh_product ($sku, $qty, $wh = 'BUD') {
  my $id = $db->select_value(q{INSERT INTO products (sku, name, category_id, purchase_price, sale_price)
                               VALUES (?, ?, ?, 1000, 2500) RETURNING id}, $sku, "Teszt $sku", $category);
  $pid{$sku} = $id;
  $t->post_ok('/api/v1/stock/receipts', {'X-CSRF-Token' => $t->{csrf}},
    json => {warehouse_id => $wid{$wh}, lines => [{product_id => $id, quantity => $qty}]})->status_is(201) if $qty;
  return $id;
}

subtest 'list and detail' => sub {
  $t->{csrf} = login($t, 'megtekinto@stockflow.local');
  $t->get_ok('/api/v1/orders')->status_is(200)->json_has('/data/0/order_number')
    ->json_is('/meta/total' => 44)->json_has('/meta/status_counts/fulfilled');
  $t->get_ok('/api/v1/orders?q=ORD-2026-040')->status_is(200)->json_is('/meta/total' => 1)
    ->json_is('/data/0/customer_name' => 'Tech Solutions Kft.')->json_is('/data/0/total_amount' => '268950.00');
  my $id = $t->tx->res->json('/data/0/id');

  $t->get_ok('/api/v1/orders?status=open')->status_is(200);
  my $c = $t->tx->res->json('/meta/status_counts');
  is $t->tx->res->json('/meta/total'), $c->{draft} + $c->{confirmed} + $c->{fulfilling}, 'open = draft+confirmed+fulfilling';

  $t->get_ok("/api/v1/orders/$id")->status_is(200)->json_is('/data/status' => 'confirmed')
    ->json_is('/data/items/0/sku' => 'MON-001')->json_is('/data/items/0/reserved_for_order' => 2)
    ->json_is('/data/actions' => [qw(start fulfil cancel)]);
  $t->get_ok('/api/v1/orders?status=bogus')->status_is(422);
  $t->get_ok('/api/v1/orders/999999')->status_is(404);

  # Megtekintő (viewer) nem írhat.
  $t->post_ok('/api/v1/orders', {'X-CSRF-Token' => $t->{csrf}}, json => {})->status_is(403);
};

subtest 'create and edit a draft' => sub {
  $t->{csrf} = login($t, 'munkatars@stockflow.local');
  my $h = {'X-CSRF-Token' => $t->{csrf}};

  $t->post_ok('/api/v1/orders', $h, json => {customer_id => $supplier, warehouse_id => $wid{BUD},
    lines => [{product_id => $pid{'MON-001'}, quantity => 1}]})
    ->status_is(422)->json_is('/error/details/customer_id' => 'not_customer');
  $t->post_ok('/api/v1/orders', $h, json => {customer_id => $customer, warehouse_id => $wid{BUD}, lines => []})
    ->status_is(422)->json_is('/error/details/lines' => 'required');
  $t->post_ok('/api/v1/orders', $h, json => {customer_id => $customer, warehouse_id => $wid{BUD},
    lines => [{product_id => $pid{'MON-001'}, quantity => 0}, {product_id => $pid{'ACC-023'}, quantity => 1}]})
    ->status_is(422)->json_is('/error/details/lines.0.quantity' => 'too_small');
  $t->post_ok('/api/v1/orders', $h, json => {customer_id => $customer, warehouse_id => $wid{BUD},
    lines => [{product_id => $pid{'ACC-023'}, quantity => 1}]})
    ->status_is(422)->json_is('/error/details/lines.0.product_id' => 'archived');

  my $before = balance('MON-001', 'BUD');
  $t->post_ok('/api/v1/orders', $h, json => {customer_id => $customer, warehouse_id => $wid{BUD}, notes => 'Teszt',
    lines => [{product_id => $pid{'MON-001'}, quantity => 2}, {product_id => $pid{'KEY-002'}, quantity => 1, unit_price => '100.5'}]})
    ->status_is(201)->json_is('/data/status' => 'draft')->json_like('/data/order_number' => qr/^ORD-\d{4}-045$/)
    ->json_is('/data/items/1/unit_price' => '100.50')->json_is('/data/actions' => [qw(update confirm cancel delete)]);
  my $o = $t->tx->res->json('/data');
  my $sale = $db->select_value('SELECT sale_price FROM products WHERE id = ?', $pid{'MON-001'});
  is $o->{total_amount}, sprintf('%.2f', 2 * $sale + 100.5), 'total computed in the database';
  is balance('MON-001', 'BUD'), $before, 'a draft does not touch stock';

  $t->patch_ok("/api/v1/orders/$o->{id}", $h, json => {lines => [{product_id => $pid{'MON-001'}, quantity => 3}]})
    ->status_is(200)->json_is('/data/total_amount' => sprintf('%.2f', 3 * $sale))->json_is('/data/item_count' => 1);
  $t->patch_ok("/api/v1/orders/$o->{id}", $h, json => {warehouse_id => $wid{DEB}, notes => ''})
    ->status_is(200)->json_is('/data/warehouse_code' => 'DEB')->json_is('/data/notes' => undef);
  $t->patch_ok("/api/v1/orders/$o->{id}", $h, json => {})->status_is(422);

  $t->delete_ok("/api/v1/orders/$o->{id}", $h)->status_is(204);
  $t->get_ok("/api/v1/orders/$o->{id}")->status_is(404);
  is $db->select_value(q{SELECT count(*) FROM audit_events WHERE entity_type = 'sales_order' AND entity_id = ?}, $o->{id}),
    4, 'created, 2× updated, deleted are audited';
};

subtest 'confirm reserves, fulfil issues' => sub {
  my $h = {'X-CSRF-Token' => $t->{csrf}};
  fresh_product('TST-100', 10);
  fresh_product('TST-101', 5);

  $t->post_ok('/api/v1/orders', $h, json => {customer_id => $customer, warehouse_id => $wid{BUD},
    lines => [{product_id => $pid{'TST-100'}, quantity => 4}, {product_id => $pid{'TST-101'}, quantity => 6}]})
    ->status_is(201);
  my $id = $t->tx->res->json('/data/id');

  # 6 > 5: semmi nem foglalódik le, még az a tétel sem, amelyikre elég lenne a készlet.
  $t->post_ok("/api/v1/orders/$id/confirm", $h)->status_is(409)->json_is('/error/code' => 'insufficient_stock')
    ->json_is('/error/details/lines' => [{product_id => $pid{'TST-101'}, sku => 'TST-101', requested => 6, available => 5}]);
  is balance('TST-100', 'BUD'), {on_hand => 10, reserved => 0}, 'all or nothing';

  $t->patch_ok("/api/v1/orders/$id", $h, json => {lines => [{product_id => $pid{'TST-100'}, quantity => 4},
    {product_id => $pid{'TST-101'}, quantity => 5}]})->status_is(200);
  $t->post_ok("/api/v1/orders/$id/confirm", $h)->status_is(200)->json_is('/data/status' => 'confirmed')
    ->json_has('/data/confirmed_at')->json_is('/data/items/0/reserved_for_order' => 4);
  is balance('TST-100', 'BUD'), {on_hand => 10, reserved => 4}, 'reserved, still on hand';
  is balance('TST-101', 'BUD'), {on_hand => 5, reserved => 5};

  # A lefoglalt készlet nem vezethető át máshová, és nem foglalható le kétszer.
  $t->post_ok('/api/v1/stock/transfers', $h, json => {from_warehouse_id => $wid{BUD}, to_warehouse_id => $wid{DEB},
    lines => [{product_id => $pid{'TST-101'}, quantity => 1}]})->status_is(409);
  $t->post_ok("/api/v1/orders/$id/confirm", $h)->status_is(409)->json_is('/error/code' => 'invalid_transition');
  $t->patch_ok("/api/v1/orders/$id", $h, json => {notes => 'x'})->status_is(409);
  $t->delete_ok("/api/v1/orders/$id", $h)->status_is(409);

  $t->post_ok("/api/v1/orders/$id/start", $h)->status_is(200)->json_is('/data/status' => 'fulfilling');
  $t->post_ok("/api/v1/orders/$id/fulfil", $h)->status_is(200)->json_is('/data/status' => 'fulfilled')
    ->json_has('/data/fulfilled_at')->json_is('/data/actions' => []);
  is balance('TST-100', 'BUD'), {on_hand => 6, reserved => 0}, 'issued';
  is balance('TST-101', 'BUD'), {on_hand => 0, reserved => 0};
  is $db->select_value(q{SELECT count(*) FROM stock_movements WHERE reference_type = 'sales_order'
                          AND reference_id = ? AND movement_type = 'issue'}, $id), 2, 'one issue per line';
  is $db->select_value(q{SELECT string_agg(DISTINCT status, ',') FROM stock_reservations WHERE order_id = ?}, $id),
    'consumed', 'reservations consumed';

  $t->post_ok("/api/v1/orders/$id/fulfil", $h)->status_is(409)->json_is('/error/details/status' => 'fulfilled');
  $t->post_ok("/api/v1/orders/$id/cancel", $h)->status_is(409);

  ok consistent(), 'ledger, balances and reservations agree';
};

subtest 'cancel releases reservations' => sub {
  my $h = {'X-CSRF-Token' => $t->{csrf}};
  fresh_product('TST-200', 8);
  $t->post_ok('/api/v1/orders', $h, json => {customer_id => $customer, warehouse_id => $wid{BUD},
    lines => [{product_id => $pid{'TST-200'}, quantity => 8}]})->status_is(201);
  my $id = $t->tx->res->json('/data/id');
  $t->post_ok("/api/v1/orders/$id/confirm", $h)->status_is(200);
  is balance('TST-200', 'BUD'), {on_hand => 8, reserved => 8};

  $t->post_ok("/api/v1/products/$pid{'TST-200'}/archive", $h)->status_is(409)
    ->json_is('/error/code' => 'product_in_open_orders');

  $t->post_ok("/api/v1/orders/$id/cancel", $h, json => {reason => 'Vevő visszamondta'})->status_is(200)
    ->json_is('/data/status' => 'cancelled')->json_has('/data/cancelled_at');
  is balance('TST-200', 'BUD'), {on_hand => 8, reserved => 0}, 'released, nothing left the warehouse';
  is $db->select_value('SELECT status FROM stock_reservations WHERE order_id = ?', $id), 'released';
  my $events = $t->get_ok("/api/v1/orders/$id")->tx->res->json('/data/events');
  is [map { $_->{event_type} } @$events], [qw(order.created order.confirmed order.cancelled)], 'timeline';
  is $events->[-1]{payload}{reason}, 'Vevő visszamondta';

  # Piszkozat is törölhető, kéréstörzs nélkül.
  $t->post_ok('/api/v1/orders', $h, json => {customer_id => $customer, warehouse_id => $wid{BUD},
    lines => [{product_id => $pid{'TST-200'}, quantity => 1}]})->status_is(201);
  $t->post_ok('/api/v1/orders/' . $t->tx->res->json('/data/id') . '/cancel', $h)->status_is(200);
  ok consistent(), 'ledger, balances and reservations agree';
};

# Minden callbacket külön folyamatban, saját adatbázis-kapcsolattal futtat. A
# $gate_sql zárat a szülő addig tartja, amíg minden gyerekfolyamat rá nem vár,
# így a gyerekek valóban egyszerre futnak. A kilépési kódokat adja vissza.
sub race ($gate_sql, $gate_bind, @jobs) {
  my $gate = StockFlow::Database->from_url($ENV{STOCKFLOW_TEST_DATABASE_URL});
  $gate->dbh->begin_work;
  $gate->select_value($gate_sql, @$gate_bind);

  $db->disconnect;
  my @kids;
  for my $job (@jobs) {
    my $pid = fork // die "fork: $!";
    if (!$pid) {
      my $cdb = StockFlow::Database->from_url($ENV{STOCKFLOW_TEST_DATABASE_URL});
      my $ok  = eval { $job->(service($cdb)); 1 };
      my $err = $@;
      $cdb->disconnect;
      POSIX::_exit($ok ? 0 : !(ref $err && $err->can('code')) ? 99
        : $err->code eq 'insufficient_stock' ? 10 : $err->code eq 'invalid_transition' ? 11 : 20);
    }
    push @kids, $pid;
  }

  my $waiting = 0;
  for (1 .. 100) {
    $gate->select_value('SELECT pg_stat_clear_snapshot()');
    $waiting = $gate->select_value(q{SELECT count(*) FROM pg_stat_activity
                                      WHERE datname = current_database() AND wait_event_type = 'Lock'});
    last if $waiting >= @jobs;
    select undef, undef, undef, 0.05;
  }
  is $waiting, scalar @jobs, 'all workers are blocked on the same lock';
  $gate->dbh->commit;
  $gate->disconnect;
  return sort map { waitpid($_, 0); $? >> 8 } @kids;
}

subtest 'concurrent confirmations cannot over-reserve' => sub {
  my $h = {'X-CSRF-Token' => $t->{csrf}};
  fresh_product('TST-300', 10);
  my @ids;
  for (1 .. 2) {
    $t->post_ok('/api/v1/orders', $h, json => {customer_id => $customer, warehouse_id => $wid{BUD},
      lines => [{product_id => $pid{'TST-300'}, quantity => 7}]})->status_is(201);
    push @ids, $t->tx->res->json('/data/id');
  }
  my @codes = race('SELECT 1 FROM stock_balances WHERE product_id = ? AND warehouse_id = ? FOR UPDATE',
    [$pid{'TST-300'}, $wid{BUD}], map { my $id = $_; sub ($svc) { $svc->confirm($id, {user_id => $staff}) } } @ids);
  is \@codes, [0, 10], 'one order reserved 7, the other got insufficient_stock';
  is balance('TST-300', 'BUD'), {on_hand => 10, reserved => 7};
  is $db->select_value(q{SELECT count(*) FROM sales_orders WHERE id IN (?, ?) AND status = 'confirmed'}, @ids), 1;
  ok consistent(), 'ledger, balances and reservations agree';
};

subtest 'an order is fulfilled exactly once' => sub {
  my $h = {'X-CSRF-Token' => $t->{csrf}};
  fresh_product('TST-400', 5);
  $t->post_ok('/api/v1/orders', $h, json => {customer_id => $customer, warehouse_id => $wid{BUD},
    lines => [{product_id => $pid{'TST-400'}, quantity => 3}]})->status_is(201);
  my $id = $t->tx->res->json('/data/id');
  $t->post_ok("/api/v1/orders/$id/confirm", $h)->status_is(200);

  my @codes = race('SELECT 1 FROM sales_orders WHERE id = ? FOR UPDATE', [$id],
    (sub ($svc) { $svc->fulfil($id, {user_id => $staff}) }) x 2);
  is \@codes, [0, 11], 'second fulfil sees the order already fulfilled';
  is balance('TST-400', 'BUD'), {on_hand => 2, reserved => 0}, 'issued once';
  is $db->select_value(q{SELECT count(*) FROM stock_movements WHERE reference_type = 'sales_order' AND reference_id = ?}, $id),
    1, 'one issue movement';
  ok consistent(), 'ledger, balances and reservations agree';
};

subtest 'fulfil and cancel racing: one wins, stock stays consistent' => sub {
  my $h = {'X-CSRF-Token' => $t->{csrf}};
  fresh_product('TST-500', 4);
  $t->post_ok('/api/v1/orders', $h, json => {customer_id => $customer, warehouse_id => $wid{BUD},
    lines => [{product_id => $pid{'TST-500'}, quantity => 4}]})->status_is(201);
  my $id = $t->tx->res->json('/data/id');
  $t->post_ok("/api/v1/orders/$id/confirm", $h)->status_is(200);

  my @codes = race('SELECT 1 FROM sales_orders WHERE id = ? FOR UPDATE', [$id],
    sub ($svc) { $svc->fulfil($id, {user_id => $staff}) },
    sub ($svc) { $svc->cancel($id, {}, {user_id => $staff}) });
  is \@codes, [0, 11], 'exactly one transition happened';
  my $status = $db->select_value('SELECT status FROM sales_orders WHERE id = ?', $id);
  is balance('TST-500', 'BUD'), $status eq 'fulfilled' ? {on_hand => 0, reserved => 0} : {on_hand => 4, reserved => 0},
    "stock matches the winner ($status)";
  ok consistent(), 'ledger, balances and reservations agree';
};

done_testing;
