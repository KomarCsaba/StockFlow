# Készletműveletek: bevételezés, átvezetés, korrekció, valamint egy valódi
# párhuzamossági teszt, amely külön folyamatokból bizonyítja, hogy egyidejű
# átvezetések sem vihetik negatívba a szabad készletet.
use Test2::V0;
use experimental qw(signatures);
use Mojo::File qw(curfile);
use lib curfile->dirname->sibling('lib')->to_string, curfile->dirname->child('lib')->to_string;
use StockFlow::Test qw(reset_database test_app login test_db);
use StockFlow::Seed;
use StockFlow::Database;
use StockFlow::Repository::AuditRepository;
use StockFlow::Repository::StockRepository;
use StockFlow::Repository::WarehouseRepository;
use StockFlow::Service::InventoryService;

my $db = reset_database();
StockFlow::Seed->new(db => $db)->run;
my $t = test_app();

my %pid = map { $_->{sku} => $_->{id} } @{$db->select_all('SELECT id, sku FROM products')};
my %wid = map { $_->{code} => $_->{id} } @{$db->select_all('SELECT id, code FROM warehouses')};
my $supplier = $db->select_value(q{SELECT id FROM partners WHERE name = 'TechImport Hungária Kft.'});
my $customer = $db->select_value(q{SELECT id FROM partners WHERE name = 'Tech Solutions Kft.'});

sub balance ($sku, $wh) {
  $db->select_one('SELECT quantity_on_hand AS on_hand, quantity_reserved AS reserved FROM stock_balances
                    WHERE product_id = ? AND warehouse_id = ?', $pid{$sku}, $wid{$wh})
    // {on_hand => 0, reserved => 0};
}

sub ledger_matches_balances () {
  return 0 == $db->select_value(q{
    SELECT count(*) FROM stock_balances b
      LEFT JOIN (SELECT product_id, warehouse_id, sum(quantity) q FROM stock_movements GROUP BY 1, 2) m
             USING (product_id, warehouse_id)
     WHERE b.quantity_on_hand <> COALESCE(m.q, 0)});
}

subtest 'read endpoints' => sub {
  login($t, 'megtekinto@stockflow.local');
  $t->get_ok('/api/v1/warehouses')->status_is(200)->json_is('/data/0/code' => 'BUD')
    ->json_has('/data/0/stock_value')->json_has('/data/0/quantity_reserved');
  $t->get_ok("/api/v1/warehouses/$wid{BUD}/stock?q=mx+keys")->status_is(200)
    ->json_is('/warehouse/code' => 'BUD')->json_is('/data/0/sku' => 'KEY-002')
    ->json_is('/data/0/quantity_on_hand' => 12)->json_is('/data/0/quantity_available' => 9);
  $t->get_ok("/api/v1/warehouses/$wid{SZE}/stock?in_stock_only=1&per_page=200")->status_is(200);
  ok !(grep { $_->{quantity_on_hand} == 0 } @{$t->tx->res->json('/data')}), 'in_stock_only filter';
  $t->get_ok('/api/v1/stock/movements?type=correction')->status_is(200)
    ->json_is('/meta/total' => 1)->json_is('/data/0/sku' => 'CAB-018');
  $t->get_ok('/api/v1/warehouses/999/stock')->status_is(404);

  my $csrf = $t->get_ok('/api/v1/auth/csrf')->tx->res->json('/csrf_token');
  $t->post_ok('/api/v1/stock/receipts', {'X-CSRF-Token' => $csrf}, json => {})->status_is(403,
    'viewers cannot move stock');
};

my %h = ('X-CSRF-Token' => login($t, 'munkatars@stockflow.local'));

subtest 'receipt' => sub {
  $t->post_ok('/api/v1/stock/receipts', \%h, json => {warehouse_id => $wid{DEB}})->status_is(422)
    ->json_is('/error/details/lines' => 'required');
  $t->post_ok('/api/v1/stock/receipts', \%h, json => {warehouse_id => $wid{DEB}, supplier_id => $customer,
    lines => [{product_id => $pid{'MOU-003'}, quantity => 0}, {product_id => $pid{'ACC-023'}, quantity => 1},
              {product_id => $pid{'ACC-023'}, quantity => 2}, 'x']})
    ->status_is(422)
    ->json_is('/error/details/lines.0.quantity' => 'too_small')
    ->json_is('/error/details/lines.2.product_id' => 'duplicate')
    ->json_is('/error/details/lines.3' => 'invalid');
  $t->post_ok('/api/v1/stock/receipts', \%h, json => {warehouse_id => $wid{DEB}, supplier_id => $customer,
    lines => [{product_id => $pid{'ACC-023'}, quantity => 1}]})->status_is(422)
    ->json_is('/error/details/supplier_id' => 'not_found', 'customer-only partner is not a supplier')
    ;
  $t->post_ok('/api/v1/stock/receipts', \%h, json => {warehouse_id => $wid{DEB},
    lines => [{product_id => $pid{'ACC-023'}, quantity => 1}]})->status_is(422)
    ->json_is('/error/details/lines.0.product_id' => 'archived');

  my $before_mx = balance('MOU-003', 'DEB');
  $t->post_ok('/api/v1/stock/receipts', \%h, json => {warehouse_id => $wid{DEB}, supplier_id => $supplier,
    reference => 'SZL-2026-1201', lines => [{product_id => $pid{'MOU-003'}, quantity => 12},
                                            {product_id => $pid{'KEY-002'}, quantity => 5}]})
    ->status_is(201)->json_is('/data/lines' => 2);
  is balance('MOU-003', 'DEB')->{on_hand}, $before_mx->{on_hand} + 12, 'balance row created and increased';
  is balance('KEY-002', 'DEB')->{on_hand}, 10, 'second line booked';

  $t->get_ok("/api/v1/stock/movements?product_id=$pid{'MOU-003'}")->status_is(200)
    ->json_is('/data/0/movement_type' => 'receipt')->json_is('/data/0/quantity' => 12)
    ->json_is('/data/0/partner_name' => 'TechImport Hungária Kft.')
    ->json_like('/data/0/reason' => qr/SZL-2026-1201/)
    ->json_is('/data/0/created_by_name' => 'Nagy Péter');
  ok ledger_matches_balances(), 'ledger and balances agree';
};

subtest 'transfer' => sub {
  # KEY-002 a BUD raktárban: 12 fizikai, ebből 3-at a visszaigazolt mintarendelés foglal => 9 szabad
  $t->post_ok('/api/v1/stock/transfers', \%h, json => {from_warehouse_id => $wid{BUD}, to_warehouse_id => $wid{BUD},
    lines => [{product_id => $pid{'KEY-002'}, quantity => 1}]})->status_is(422)
    ->json_is('/error/details/to_warehouse_id' => 'same_as_source');

  $t->post_ok('/api/v1/stock/transfers', \%h, json => {from_warehouse_id => $wid{BUD}, to_warehouse_id => $wid{SZE},
    lines => [{product_id => $pid{'KEY-002'}, quantity => 10}]})->status_is(409)
    ->json_is('/error/code' => 'insufficient_stock')
    ->json_is('/error/details/lines/0/available' => 9, 'reserved units are not transferable');
  is balance('KEY-002', 'BUD')->{on_hand}, 12, 'failed transfer changed nothing';

  # Többtételes átvezetés, ahol a második tétel hibás: mindent vagy semmit.
  $t->post_ok('/api/v1/stock/transfers', \%h, json => {from_warehouse_id => $wid{BUD}, to_warehouse_id => $wid{SZE},
    lines => [{product_id => $pid{'NET-013'}, quantity => 5}, {product_id => $pid{'MOU-003'}, quantity => 1}]})
    ->status_is(409)->json_is('/error/details/lines/0/sku' => 'MOU-003');
  is balance('NET-013', 'BUD')->{on_hand}, 25, 'no partial transfer';

  $t->post_ok('/api/v1/stock/transfers', \%h, json => {from_warehouse_id => $wid{BUD}, to_warehouse_id => $wid{SZE},
    lines => [{product_id => $pid{'KEY-002'}, quantity => 9}]})->status_is(201)->json_has('/data/transfer_group');
  is balance('KEY-002', 'BUD'), {on_hand => 3, reserved => 3}, 'source keeps exactly the reserved units';
  is balance('KEY-002', 'SZE')->{on_hand}, 12, 'target increased';

  my $group = $t->tx->res->json('/data/transfer_group');
  my $legs = $db->select_all('SELECT movement_type, quantity FROM stock_movements WHERE transfer_group = ? ORDER BY quantity', $group);
  is $legs, [{movement_type => 'transfer_out', quantity => -9}, {movement_type => 'transfer_in', quantity => 9}],
    'both legs share one transfer group';
  ok ledger_matches_balances(), 'ledger and balances agree';
};

subtest 'corrections' => sub {
  my $receipt = $db->select_value(q{SELECT id FROM stock_movements WHERE movement_type = 'receipt'
                                     AND product_id = ? AND warehouse_id = ? ORDER BY id DESC LIMIT 1},
    $pid{'MOU-003'}, $wid{DEB});
  $t->post_ok("/api/v1/stock/movements/$receipt/corrections", \%h, json => {quantity => 2})->status_is(422)
    ->json_is('/error/details/reason' => 'required');
  $t->post_ok("/api/v1/stock/movements/$receipt/corrections", \%h, json => {quantity => 13, reason => 'x'})
    ->status_is(409)->json_is('/error/code' => 'correction_exceeds_receipt')->json_is('/error/details/remaining' => 12);
  $t->post_ok("/api/v1/stock/movements/$receipt/corrections", \%h,
    json => {quantity => 2, reason => 'Két darab sérülten érkezett, visszaküldve'})
    ->status_is(201)->json_is('/data/remaining' => 10);
  $t->post_ok("/api/v1/stock/movements/$receipt/corrections", \%h, json => {quantity => 11, reason => 'x'})
    ->status_is(409)->json_is('/error/details/remaining' => 10, 'remaining accounts for earlier corrections');
  is balance('MOU-003', 'DEB')->{on_hand}, 10, 'correction reduced stock';

  my $original = $db->select_one('SELECT quantity FROM stock_movements WHERE id = ?', $receipt);
  is $original->{quantity}, 12, 'original ledger entry untouched';

  my $issue = $db->select_value(q{SELECT id FROM stock_movements WHERE movement_type = 'issue' LIMIT 1});
  $t->post_ok("/api/v1/stock/movements/$issue/corrections", \%h, json => {quantity => 1, reason => 'x'})
    ->status_is(409)->json_is('/error/code' => 'not_correctable');
  ok ledger_matches_balances(), 'ledger and balances agree';
};

subtest 'concurrent transfers cannot oversell' => sub {
  # NET-011 a DEB raktárban: pontosan 10 szabad darabra állítjuk.
  my $start = balance('NET-011', 'DEB');
  my $admin = $db->select_value(q{SELECT id FROM users WHERE role = 'admin'});
  StockFlow::Service::InventoryService->new(db => $db, stock => StockFlow::Repository::StockRepository->new(db => $db),
    warehouses => StockFlow::Repository::WarehouseRepository->new(db => $db),
    audit => StockFlow::Repository::AuditRepository->new(db => $db))
    ->receive({warehouse_id => $wid{DEB}, lines => [{product_id => $pid{'NET-011'}, quantity => 10 - ($start->{on_hand} - $start->{reserved})}]},
      {user_id => $admin}) if $start->{on_hand} - $start->{reserved} != 10;
  is balance('NET-011', 'DEB')->{on_hand} - balance('NET-011', 'DEB')->{reserved}, 10, '10 free units';

  # A szülőfolyamat tartja a sorzárat, így mindkét gyerekfolyamat eljut a
  # SELECT ... FOR UPDATE-ig, és ott együtt várakozik; a zár elengedése után
  # valóban egyszerre versenyeznek.
  my $gate = StockFlow::Database->from_url($ENV{STOCKFLOW_TEST_DATABASE_URL});
  $gate->dbh->begin_work;
  $gate->select_value('SELECT 1 FROM stock_balances WHERE product_id = ? AND warehouse_id = ? FOR UPDATE',
    $pid{'NET-011'}, $wid{DEB});

  $db->disconnect;    # a gyerekfolyamatok nem használhatják a szülő socketjét
  my @kids;
  for my $target (qw(BUD SZE)) {
    my $pid = fork // die "fork: $!";
    if (!$pid) {
      my $cdb = StockFlow::Database->from_url($ENV{STOCKFLOW_TEST_DATABASE_URL});
      my $svc = StockFlow::Service::InventoryService->new(db => $cdb,
        stock => StockFlow::Repository::StockRepository->new(db => $cdb),
        warehouses => StockFlow::Repository::WarehouseRepository->new(db => $cdb),
        audit => StockFlow::Repository::AuditRepository->new(db => $cdb));
      my $ok = eval {
        $svc->transfer({from_warehouse_id => $wid{DEB}, to_warehouse_id => $wid{$target},
          lines => [{product_id => $pid{'NET-011'}, quantity => 7}]}, {user_id => $admin});
        1;
      };
      my $err = $@;
      $cdb->disconnect;
      require POSIX;
      POSIX::_exit($ok ? 0 : (ref $err && $err->can('code') && $err->code eq 'insufficient_stock') ? 10 : 20);
    }
    push @kids, $pid;
  }

  # Megvárjuk, amíg mindkét gyerekfolyamat a sorzárra várakozik.
  my $waiting = 0;
  for (1 .. 100) {
    $gate->select_value('SELECT pg_stat_clear_snapshot()');    # a statisztikát tranzakciónként gyorsítótárazza
    $waiting = $gate->select_value(q{SELECT count(*) FROM pg_stat_activity
                                      WHERE datname = current_database() AND wait_event_type = 'Lock'});
    last if $waiting >= 2;
    select undef, undef, undef, 0.05;
  }
  is $waiting, 2, 'both transfers are waiting on the same balance row';
  $gate->dbh->commit;
  $gate->disconnect;

  my @codes = map { waitpid($_, 0); $? >> 8 } @kids;
  is [sort @codes], [0, 10], 'exactly one transfer succeeded, the other got insufficient_stock';
  is balance('NET-011', 'DEB')->{on_hand} - balance('NET-011', 'DEB')->{reserved}, 3, '10 - 7 = 3 left';
  ok ledger_matches_balances(), 'ledger and balances agree';
};

done_testing;
