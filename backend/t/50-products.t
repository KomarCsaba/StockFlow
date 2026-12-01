# Termék API: jogosultságok, listázás, szűrés, rendezés, létrehozás,
# módosítás, archiválás és törlés szabályai, kategóriák.
use Test2::V0;
use experimental qw(signatures);
use Mojo::File qw(curfile);
use lib curfile->dirname->sibling('lib')->to_string, curfile->dirname->child('lib')->to_string;
use StockFlow::Test qw(reset_database test_app login);
use StockFlow::Seed;

my $db = reset_database();
StockFlow::Seed->new(db => $db)->run;
my $t = test_app();

my $id_of = sub ($sku) { $db->select_value('SELECT id FROM products WHERE sku = ?', $sku) };

subtest 'authentication and roles' => sub {
  $t->get_ok('/api/v1/products')->status_is(401);
  login($t, 'megtekinto@stockflow.local');
  $t->get_ok('/api/v1/products')->status_is(200);
  my $csrf = $t->get_ok('/api/v1/auth/csrf')->tx->res->json('/csrf_token');
  $t->post_ok('/api/v1/products', {'X-CSRF-Token' => $csrf}, json => {sku => 'X-1', name => 'x'})
    ->status_is(403)->json_is('/error/code' => 'forbidden');
};

my $csrf = login($t, 'munkatars@stockflow.local');
my %h = ('X-CSRF-Token' => $csrf);

subtest 'list: default view, stock figures, pagination' => sub {
  $t->get_ok('/api/v1/products?per_page=5')->status_is(200)
    ->json_is('/meta/total' => 22, 'archived product hidden by default')
    ->json_is('/meta/per_page' => 5)
    ->json_is('/data/0/sku' => 'AUD-020', 'sorted by SKU');
  is scalar @{$t->tx->res->json('/data')}, 5, 'page size respected';

  $t->get_ok('/api/v1/products?q=mx+keys')->status_is(200)
    ->json_is('/meta/total' => 1)
    ->json_is('/data/0/sku' => 'KEY-002')
    ->json_is('/data/0/quantity_on_hand' => 20)
    ->json_is('/data/0/quantity_reserved' => 3, 'reserved by the confirmed example order')
    ->json_is('/data/0/quantity_available' => 17)
    ->json_is('/data/0/sale_price' => '42990.00', 'money is a decimal string')
    ->json_is('/data/0/category_name' => 'Billentyűzetek és egerek');
};

subtest 'list: filters and sorting' => sub {
  $t->get_ok('/api/v1/products?stock_status=out_of_stock&per_page=100')->status_is(200);
  my @out = map { $_->{sku} } @{$t->tx->res->json('/data')};
  ok((grep { $_ eq 'MOU-003' } @out), 'never-received product is out of stock');
  ok !(grep { $_ eq 'MON-001' } @out), 'stocked product is not';

  $t->get_ok('/api/v1/products?stock_status=low&per_page=100')->status_is(200);
  ok((grep { $_->{sku} eq 'AUD-021' } @{$t->tx->res->json('/data')}), '7 of reorder level 10 is low');

  $t->get_ok('/api/v1/products?status=archived')->status_is(200)
    ->json_is('/meta/total' => 1)->json_is('/data/0/sku' => 'ACC-023');

  my $cat = $db->select_value(q{SELECT id FROM categories WHERE name = 'Laptopok'});
  $t->get_ok("/api/v1/products?category_id=$cat")->status_is(200)->json_is('/meta/total' => 3);

  $t->get_ok('/api/v1/products?sort=sale_price&order=desc&per_page=1')->status_is(200)
    ->json_is('/data/0/sku' => 'LAP-009', 'most expensive first');

  $t->get_ok('/api/v1/products?q=100%25')->status_is(200)->json_is('/meta/total' => 0,
    'LIKE wildcards in the search term are escaped');

  $t->get_ok('/api/v1/products?sort=password_hash')->status_is(422)
    ->json_is('/error/details/sort' => 'invalid', 'sort column is whitelisted');
  $t->get_ok('/api/v1/products?per_page=1000')->status_is(422);
};

subtest 'detail with per-warehouse stock and movements' => sub {
  my $id = $id_of->('NET-013');
  $t->get_ok("/api/v1/products/$id")->status_is(200)
    ->json_is('/data/sku' => 'NET-013')
    ->json_is('/data/has_history' => Mojo::JSON::true)
    ->json_is('/data/stock/0/warehouse_code' => 'BUD')
    ->json_is('/data/stock/0/quantity_on_hand' => 25);
  $t->get_ok("/api/v1/products/$id/movements")->status_is(200);
  my @types = map { $_->{movement_type} } @{$t->tx->res->json('/data')};
  ok((grep { $_ eq 'transfer_in' } @types) && (grep { $_ eq 'receipt' } @types), 'ledger entries listed');

  $t->get_ok('/api/v1/products/999999')->status_is(404)->json_is('/error/code' => 'not_found');
};

my $new_id;
subtest 'create' => sub {
  $t->post_ok('/api/v1/products', \%h, json => {})->status_is(422)
    ->json_is('/error/details/sku' => 'required')->json_is('/error/details/name' => 'required');

  $t->post_ok('/api/v1/products', \%h, json => {sku => 'bad sku!', name => 'X', sale_price => '1.234'})
    ->status_is(422)->json_is('/error/details/sku' => 'invalid')
    ->json_is('/error/details/sale_price' => 'invalid');

  $t->post_ok('/api/v1/products', \%h, json => {sku => 'MON-001', name => 'Duplicate'})
    ->status_is(409)->json_is('/error/code' => 'sku_taken');

  $t->post_ok('/api/v1/products', \%h, json => {sku => 'X-1', name => 'X', category_id => 99999})
    ->status_is(422)->json_is('/error/details/category_id' => 'not_found');

  $t->post_ok('/api/v1/products', \%h, json => {sku => 'TST-1', name => 'Empty fields', purchase_price => '',
    reorder_level => '', unit => ''})->status_is(201)
    ->json_is('/data/purchase_price' => '0.00', 'empty optional field falls back to its default')
    ->json_is('/data/reorder_level' => 0)->json_is('/data/unit' => 'db');
  my $tst = $t->tx->res->json('/data/id');
  $t->patch_ok("/api/v1/products/$tst", \%h, json => {sale_price => ''})->status_is(422)
    ->json_is('/error/details/sale_price' => 'required', 'cannot blank a NOT NULL field on update');
  $t->delete_ok("/api/v1/products/$tst", \%h)->status_is(204);

  my $cat = $db->select_value(q{SELECT id FROM categories WHERE name = 'Audio'});
  $t->post_ok('/api/v1/products', \%h, json => {
    sku => ' aud-099 ', name => '  Teszt hangszóró ', category_id => $cat,
    purchase_price => 10000, sale_price => '14990.5', reorder_level => 2,
  })->status_is(201)
    ->json_is('/data/sku' => 'AUD-099', 'SKU trimmed and upper-cased')
    ->json_is('/data/name' => 'Teszt hangszóró')
    ->json_is('/data/sale_price' => '14990.50')
    ->json_is('/data/purchase_price' => '10000.00')
    ->json_is('/data/unit' => 'db')
    ->json_is('/data/stock_status' => 'out_of_stock')
    ->header_like(Location => qr{^/api/v1/products/\d+$});
  $new_id = $t->tx->res->json('/data/id');

  is $db->select_value(q{SELECT count(*) FROM audit_events WHERE event_type = 'product.created' AND entity_id = ?}, $new_id),
    1, 'creation audited';
};

subtest 'update' => sub {
  $t->patch_ok("/api/v1/products/$new_id", \%h, json => {})->status_is(422);
  $t->patch_ok("/api/v1/products/$new_id", \%h, json => {sale_price => '15990', sku => 'AUD-100'})
    ->status_is(200)->json_is('/data/sale_price' => '15990.00')->json_is('/data/sku' => 'AUD-100',
      'SKU editable while the product has no history');

  my $audit = $db->select_one(q{SELECT payload FROM audit_events WHERE event_type = 'product.updated'
                                ORDER BY id DESC LIMIT 1});
  is Mojo::JSON::decode_json($audit->{payload})->{changes}{sale_price}, ['14990.50', '15990.00'],
    'audit keeps old and new values';

  my $mon = $id_of->('MON-001');
  $t->patch_ok("/api/v1/products/$mon", \%h, json => {sku => 'MON-999'})
    ->status_is(409)->json_is('/error/code' => 'sku_locked');
  $t->patch_ok("/api/v1/products/$mon", \%h, json => {name => 'Samsung 27" Monitor (S27C)'})
    ->status_is(200)->json_is('/data/name' => 'Samsung 27" Monitor (S27C)');
  $t->patch_ok("/api/v1/products/$mon", \%h, json => {category_id => undef})
    ->status_is(200)->json_is('/data/category_id' => undef, 'category can be cleared');
};

subtest 'archive rules' => sub {
  my $mon = $id_of->('MON-001');    # szerepel a visszaigazolt mintarendelésen
  $t->post_ok("/api/v1/products/$mon/archive", \%h)->status_is(409)
    ->json_is('/error/code' => 'product_in_open_orders')
    ->json_has('/error/details/orders/0');

  my $sto = $id_of->('STO-016');
  $db->execute(q{UPDATE sales_orders SET status = 'cancelled', cancelled_at = now()
                  WHERE id IN (SELECT order_id FROM sales_order_items WHERE product_id = ?)
                    AND status = 'draft'}, $sto);
  my $open = $db->select_value(q{SELECT count(*) FROM sales_order_items i JOIN sales_orders o ON o.id = i.order_id
                                  WHERE i.product_id = ? AND o.status IN ('draft','confirmed','fulfilling')}, $sto);
  is $open, 0, 'STO-016 is on no open order';
  {
    $t->post_ok("/api/v1/products/$sto/archive", \%h)->status_is(200)
      ->json_is('/data/is_archived' => Mojo::JSON::true)->json_has('/data/archived_at');
    $t->patch_ok("/api/v1/products/$sto", \%h, json => {name => 'x'})->status_is(409)
      ->json_is('/error/code' => 'product_archived');
    $t->post_ok("/api/v1/products/$sto/unarchive", \%h)->status_is(200)
      ->json_is('/data/is_archived' => Mojo::JSON::false)->json_is('/data/archived_at' => undef);
  }
};

subtest 'delete only without history' => sub {
  my $mon = $id_of->('MON-001');
  $t->delete_ok("/api/v1/products/$mon", \%h)->status_is(409)->json_is('/error/code' => 'product_in_use');
  ok $id_of->('MON-001'), 'still there';

  $t->delete_ok("/api/v1/products/$new_id", \%h)->status_is(204);
  $t->get_ok("/api/v1/products/$new_id")->status_is(404);
  $t->delete_ok("/api/v1/products/$new_id", \%h)->status_is(404);
};

subtest 'categories' => sub {
  $t->get_ok('/api/v1/categories')->status_is(200)->json_has('/data/6/active_product_count');
  $t->post_ok('/api/v1/categories', \%h, json => {name => 'Nyomtatók'})->status_is(201)
    ->json_is('/data/name' => 'Nyomtatók');
  $t->post_ok('/api/v1/categories', \%h, json => {name => 'nyomtatók'})->status_is(409)
    ->json_is('/error/code' => 'category_exists');
};

done_testing;
