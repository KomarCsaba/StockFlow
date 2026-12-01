# Dashboard és riportok: időszakok, napi/havi bontás, raktárszűrő,
# CSV-exportok (formula injection, sorlimit nélkül) és decimális pontosság.
use Test2::V0;
use experimental qw(signatures);
use Mojo::File qw(curfile);
use lib curfile->dirname->sibling('lib')->to_string, curfile->dirname->child('lib')->to_string;
use List::Util qw(sum0);
use StockFlow::Test qw(reset_database test_app login);
use StockFlow::Seed;

my $db = reset_database();
StockFlow::Seed->new(db => $db)->run;
my $t = test_app();
my $today = $db->select_value(q{SELECT (now() AT TIME ZONE 'Europe/Budapest')::date::text});

sub revenue_between ($from, $to) {
  $db->select_value(q{SELECT COALESCE(sum(total_amount), 0)::numeric(14,2) FROM sales_orders
                       WHERE status = 'fulfilled'
                         AND (fulfilled_at AT TIME ZONE 'Europe/Budapest')::date BETWEEN ?::date AND ?::date},
    $from, $to);
}

subtest 'requires login' => sub {
  $t->get_ok('/api/v1/dashboard')->status_is(401);
};

subtest 'dashboard' => sub {
  login($t, 'megtekinto@stockflow.local');
  $t->get_ok('/api/v1/dashboard')->status_is(200)->json_is('/data/period/days' => 30)
    ->json_is('/data/period/date_to' => $today);
  my $d = $t->tx->res->json('/data');

  is scalar @{$d->{sales}}, 30, 'one bucket per day, gaps filled';
  is $d->{sales}[-1]{date}, $today, 'ends today';
  is $d->{kpis}{revenue}, revenue_between($d->{period}{date_from}, $today), 'revenue = fulfilled orders in the period';
  is sprintf('%.2f', sum0(map { $_->{revenue} } @{$d->{sales}})), $d->{kpis}{revenue}, 'series adds up to the KPI';

  is $d->{kpis}{active_products}, $db->select_value('SELECT count(*) FROM products WHERE NOT is_archived');
  is $d->{kpis}{open_orders}{count},
    $db->select_value(q{SELECT count(*) FROM sales_orders WHERE status IN ('draft', 'confirmed', 'fulfilling')});
  is $d->{kpis}{stock_value}, $db->select_value(q{
    SELECT sum(b.quantity_on_hand * p.purchase_price)::numeric(14,2)
      FROM stock_balances b JOIN products p ON p.id = b.product_id
      JOIN warehouses w ON w.id = b.warehouse_id WHERE w.is_active}), 'stock value at purchase price';

  ok $d->{kpis}{low_stock_count} > 0, 'seed has low-stock products';
  ok @{$d->{low_stock}} <= 6;
  ok !grep({ $_->{quantity_available} > $_->{reorder_level} } @{$d->{low_stock}}), 'only products at or below reorder level';
  is $d->{recent_orders}[0]{order_number}, 'ORD-2026-044', 'newest order first';

  $t->get_ok('/api/v1/dashboard?days=7')->status_is(200)->json_is('/data/period/days' => 7);
  is scalar @{$t->tx->res->json('/data/sales')}, 7;
  $t->get_ok('/api/v1/dashboard?days=12')->status_is(422);
};

subtest 'sales report' => sub {
  $t->get_ok('/api/v1/reports/sales')->status_is(200)->json_is('/data/period/days' => 90)
    ->json_is('/data/period/bucket' => 'day');
  my $r = $t->tx->res->json('/data');
  is $r->{totals}{revenue}, revenue_between($r->{period}{date_from}, $r->{period}{date_to});
  is $r->{totals}{average_order}, sprintf('%.2f', $r->{totals}{revenue} / $r->{totals}{orders}), 'average order value';
  is sprintf('%.2f', sum0(map { $_->{revenue} } @{$r->{by_category}})), $r->{totals}{revenue}, 'categories add up';
  ok @{$r->{top_products}} <= 10;
  ok $r->{top_products}[0]{revenue} >= $r->{top_products}[-1]{revenue}, 'top products sorted by revenue';
  is $r->{top_customers}[0]{revenue}, $db->select_value(q{
    SELECT max(s) FROM (SELECT sum(total_amount)::numeric(14,2) s FROM sales_orders
                         WHERE status = 'fulfilled' AND (fulfilled_at AT TIME ZONE 'Europe/Budapest')::date
                               BETWEEN ?::date AND ?::date GROUP BY customer_id) x}, $r->{period}{date_from}, $today);

  # Hosszú időszaknál havi bontás jár.
  my $from = $db->select_value(q{SELECT (?::date - 199)::text}, $today);
  $t->get_ok("/api/v1/reports/sales?date_from=$from&date_to=$today")->status_is(200)
    ->json_is('/data/period/bucket' => 'month');
  ok scalar @{$t->tx->res->json('/data/series')} <= 8, 'monthly buckets';

  # A raktárszűrő szűkíti a számokat.
  my $bud = $db->select_value(q{SELECT id FROM warehouses WHERE code = 'BUD'});
  $t->get_ok("/api/v1/reports/sales?warehouse_id=$bud")->status_is(200);
  ok $t->tx->res->json('/data/totals/revenue') <= $r->{totals}{revenue};

  $t->get_ok("/api/v1/reports/sales?date_from=$today&date_to=2020-01-01")->status_is(422)
    ->json_is('/error/details/date_to' => 'before_start');
  $t->get_ok('/api/v1/reports/sales?date_from=2020-01-01&date_to=2026-01-01')->status_is(422)
    ->json_is('/error/details/date_from' => 'range_too_long');
  $t->get_ok('/api/v1/reports/sales?date_from=2026-02-30')->status_is(422)
    ->json_is('/error/details/date_from' => 'invalid');
};

subtest 'inventory report' => sub {
  $t->get_ok('/api/v1/reports/inventory')->status_is(200)->json_is('/data/by_warehouse/0/code' => 'BUD');
  my $r = $t->tx->res->json('/data');
  is sprintf('%.2f', sum0(map { $_->{stock_value} } @{$r->{by_warehouse}})), $r->{totals}{stock_value};
  is scalar @{$r->{low_stock}}, $t->get_ok('/api/v1/dashboard')->tx->res->json('/data/kpis/low_stock_count'),
    'full low-stock list matches the KPI';
  my @avail = map { $_->{quantity_available} } @{$r->{low_stock}};
  my ($first_positive) = grep { $avail[$_] > 0 } 0 .. $#avail;
  ok !defined $first_positive || !grep({ $_ <= 0 } @avail[$first_positive .. $#avail]), 'out of stock listed first';
};

subtest 'CSV exports' => sub {
  $t->get_ok('/api/v1/reports/sales/export')->status_is(200)
    ->content_type_is('text/csv; charset=UTF-8')->header_like('Content-Disposition' => qr/attachment; filename="ertekesites_/);
  my $csv = Mojo::Util::decode('UTF-8', $t->tx->res->body);
  like $csv, qr/^\x{FEFF}"Cikkszám";"Termék";"Kategória";"Eladott mennyiség";"Bevétel \(Ft\)"\r\n/, 'BOM + Hungarian header';
  my @lines = split /\r\n/, $csv;
  my $sold = $t->get_ok('/api/v1/reports/sales')->tx->res->json('/data/top_products');
  ok @lines - 1 >= @$sold, 'every product sold, not just the top 10';
  my $total = sum0 map { (split /;/)[-1] } @lines[1 .. $#lines];
  is sprintf('%.2f', $total), $t->tx->res->json('/data/totals/revenue'), 'rows add up to the period revenue';

  $t->get_ok('/api/v1/reports/low-stock/export')->status_is(200);
  is scalar(split /\r\n/, $t->tx->res->body) - 1, $t->get_ok('/api/v1/dashboard')->tx->res->json('/data/kpis/low_stock_count');

  # Formula injection: az "=" jellel kezdődő terméknév ártalmatlanítva kerül a fájlba.
  $db->execute(q{UPDATE products SET name = '=HYPERLINK("x")' WHERE sku = 'ACC-023'});
  $db->execute(q{UPDATE products SET is_archived = false, archived_at = NULL, reorder_level = 1000 WHERE sku = 'ACC-023'});
  $t->get_ok('/api/v1/reports/low-stock/export')->status_is(200)
    ->content_like(qr/;"'=HYPERLINK\(""x""\)";/, 'quoted and prefixed');

  # Nincs sorlimit: mind a 150, újrarendelési szint alatti termék bekerül az exportba.
  my $cat = $db->select_value('SELECT id FROM categories LIMIT 1');
  $db->execute(q{INSERT INTO products (sku, name, category_id, reorder_level)
                 SELECT 'BULK-' || lpad(g::text, 3, '0'), 'Tömeges teszttermék ' || g, ?, 5
                   FROM generate_series(1, 150) g}, $cat);
  my $expected = $t->get_ok('/api/v1/dashboard')->tx->res->json('/data/kpis/low_stock_count');
  ok $expected > 150, 'more than 150 low-stock products';
  $t->get_ok('/api/v1/reports/low-stock/export')->status_is(200);
  is scalar(split /\r\n/, $t->tx->res->body) - 1, $expected, 'every low-stock product is exported';
  $t->get_ok('/api/v1/reports/inventory')->status_is(200);
  is scalar @{$t->tx->res->json('/data/low_stock')}, $expected, 'and listed in the report';
};

subtest 'decimal precision' => sub {
  # 0.1 + 0.2 típusú összegek: olyan árak, amelyek bináris lebegőpontos számolásnál elcsúsznak.
  my $cat = $db->select_value('SELECT id FROM categories LIMIT 1');
  my $wh  = $db->select_value(q{SELECT id FROM warehouses WHERE code = 'SZE'});
  my @ids;
  for my $i (1 .. 3) {
    my $id = $db->select_value(q{INSERT INTO products (sku, name, category_id, purchase_price)
                                 VALUES (?, 'Pontossági teszt', ?, ?) RETURNING id}, "PREC-$i", $cat, '0.10');
    $db->execute(q{INSERT INTO stock_balances (product_id, warehouse_id, quantity_on_hand) VALUES (?, ?, 1)}, $id, $wh);
    $db->execute(q{INSERT INTO stock_movements (product_id, warehouse_id, movement_type, quantity, reason, created_by)
                   VALUES (?, ?, 'receipt', 1, 'teszt', (SELECT id FROM users LIMIT 1))}, $id, $wh);
  }
  my $sql_total = $db->select_value(q{
    SELECT sum(b.quantity_on_hand * p.purchase_price)::numeric(14,2)
      FROM stock_balances b JOIN products p ON p.id = b.product_id
      JOIN warehouses w ON w.id = b.warehouse_id WHERE w.is_active});
  $t->get_ok('/api/v1/reports/inventory')->status_is(200)->json_is('/data/totals/stock_value' => $sql_total);
  $t->get_ok('/api/v1/dashboard')->status_is(200)->json_is('/data/kpis/stock_value' => $sql_total);
  like $sql_total, qr/^\d+\.\d{2}\z/, 'two decimals, as a string';

  # Átlagos rendelési érték: NUMERIC típusban kerekítve, nem lebegőpontosan.
  my $r = $t->get_ok('/api/v1/reports/sales')->tx->res->json('/data/totals');
  is $r->{average_order}, $db->select_value('SELECT round(?::numeric / ?, 2)::numeric(14,2)', $r->{revenue}, $r->{orders});

  require StockFlow::Service::ReportService;
  is StockFlow::Service::ReportService::_change('110.00', '100.00'), 10, 'change in percent';
  is StockFlow::Service::ReportService::_change('100.05', '100.00'), 0.1, 'rounds half up (0.05% -> 0.1)';
  is StockFlow::Service::ReportService::_change('1.00', '3.00'), -66.7;
  is StockFlow::Service::ReportService::_change('5.00', '0.00'), undef, 'no base';
};

done_testing;
