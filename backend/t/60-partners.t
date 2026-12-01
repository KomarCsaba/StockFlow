# Partner API (vevők és szállítók): jogosultságok, keresés, validálás
# (pl. adószám), archiválási és törlési szabályok.
use Test2::V0;
use experimental qw(signatures);
use Mojo::File qw(curfile);
use lib curfile->dirname->sibling('lib')->to_string, curfile->dirname->child('lib')->to_string;
use StockFlow::Test qw(reset_database test_app login);
use StockFlow::Seed;

my $db = reset_database();
StockFlow::Seed->new(db => $db)->run;
my $t = test_app();
my $id_of = sub ($name) { $db->select_value('SELECT id FROM partners WHERE name = ?', $name) };

subtest 'viewer can read, not write' => sub {
  my $csrf = login($t, 'megtekinto@stockflow.local');
  $t->get_ok('/api/v1/partners')->status_is(200);
  $t->post_ok('/api/v1/partners', {'X-CSRF-Token' => $csrf}, json => {partner_type => 'customer', name => 'X'})
    ->status_is(403);
};

my %h = ('X-CSRF-Token' => login($t, 'munkatars@stockflow.local'));

subtest 'list, search, type filter, sort' => sub {
  $t->get_ok('/api/v1/partners')->status_is(200)->json_is('/meta/total' => 12);

  $t->get_ok('/api/v1/partners?type=supplier')->status_is(200)->json_is('/meta/total' => 4,
    'three suppliers plus the partner that is both');
  $t->get_ok('/api/v1/partners?type=customer')->status_is(200)->json_is('/meta/total' => 9);

  $t->get_ok('/api/v1/partners?q=debrecen')->status_is(200)->json_is('/meta/total' => 1)
    ->json_is('/data/0/name' => 'Kelet-Net Kft.', 'search covers the city');
  $t->get_ok('/api/v1/partners?q=10000001')->status_is(200)->json_is('/data/0/name' => 'Tech Solutions Kft.',
    'search covers the tax number');

  $t->get_ok('/api/v1/partners?type=customer&sort=revenue&order=desc&per_page=1')->status_is(200);
  my $top = $t->tx->res->json('/data/0');
  my $max = $db->select_value(q{SELECT max(s) FROM (SELECT sum(total_amount) s FROM sales_orders
                                 WHERE status = 'fulfilled' GROUP BY customer_id) x});
  is $top->{revenue}, $max, 'sorted by fulfilled revenue';
  ok $top->{order_count} > 0, 'order statistics included';
};

subtest 'detail with order history' => sub {
  my $id = $id_of->('Tech Solutions Kft.');
  $t->get_ok("/api/v1/partners/$id")->status_is(200)
    ->json_is('/data/has_history' => Mojo::JSON::true)
    ->json_has('/data/recent_orders/0/order_number')
    ->json_has('/data/open_order_count');
  $t->get_ok('/api/v1/partners/999999')->status_is(404);
};

my $new;
subtest 'create with validation' => sub {
  $t->post_ok('/api/v1/partners', \%h, json => {partner_type => 'reseller'})->status_is(422)
    ->json_is('/error/details/partner_type' => 'invalid')->json_is('/error/details/name' => 'required');

  $t->post_ok('/api/v1/partners', \%h, json => {partner_type => 'customer', name => 'X', email => 'nope',
    tax_number => '123', phone => 'call me'})->status_is(422)
    ->json_is('/error/details/email' => 'invalid')->json_is('/error/details/phone' => 'invalid');

  $t->post_ok('/api/v1/partners', \%h, json => {partner_type => 'customer', name => 'X', tax_number => '123'})
    ->status_is(422)->json_is('/error/details/tax_number' => 'invalid', 'Hungarian tax number format');

  $t->post_ok('/api/v1/partners', \%h, json => {partner_type => 'customer', name => 'Foreign GmbH',
    tax_number => 'DE123456789', country_code => 'de'})->status_is(201)
    ->json_is('/data/country_code' => 'DE', 'foreign tax numbers are not forced into the HU format');

  $t->post_ok('/api/v1/partners', \%h, json => {partner_type => 'customer', name => 'Dup',
    tax_number => '10000001-2-41'})->status_is(409)->json_is('/error/code' => 'tax_number_taken');

  $t->post_ok('/api/v1/partners', \%h, json => {partner_type => 'supplier', name => '  Új Beszállító Kft. ',
    tax_number => '40000001-2-13', email => 'Info@UjBeszallito.example', city => 'Győr'})
    ->status_is(201)->json_is('/data/name' => 'Új Beszállító Kft.')
    ->json_is('/data/email' => 'info@ujbeszallito.example')->json_is('/data/order_count' => 0);
  $new = $t->tx->res->json('/data/id');
};

subtest 'update rules' => sub {
  $t->patch_ok("/api/v1/partners/$new", \%h, json => {phone => '+36 96 555 0101'})->status_is(200)
    ->json_is('/data/phone' => '+36 96 555 0101');

  my $tech = $id_of->('Tech Solutions Kft.');
  $t->patch_ok("/api/v1/partners/$tech", \%h, json => {partner_type => 'supplier'})->status_is(409)
    ->json_is('/error/code' => 'partner_has_orders');
  $t->patch_ok("/api/v1/partners/$tech", \%h, json => {partner_type => 'both'})->status_is(200)
    ->json_is('/data/partner_type' => 'both', 'customer may also become a supplier');
};

subtest 'archive and delete' => sub {
  my $tech = $id_of->('Tech Solutions Kft.');
  $t->post_ok("/api/v1/partners/$tech/archive", \%h)->status_is(409)
    ->json_is('/error/code' => 'partner_has_open_orders');
  $t->delete_ok("/api/v1/partners/$tech", \%h)->status_is(409)->json_is('/error/code' => 'partner_in_use');

  my $supplier = $id_of->('Mega Disztribúció Zrt.');    # csak bevételezések hivatkoznak rá
  $t->delete_ok("/api/v1/partners/$supplier", \%h)->status_is(409)->json_is('/error/code' => 'partner_in_use');
  $t->post_ok("/api/v1/partners/$supplier/archive", \%h)->status_is(200)->json_is('/data/is_archived' => Mojo::JSON::true);
  $t->get_ok('/api/v1/partners?type=supplier')->json_is('/meta/total' => 5, 'archived one hidden; new supplier and Tech (now both) counted');
  $t->patch_ok("/api/v1/partners/$supplier", \%h, json => {name => 'x'})->status_is(409)
    ->json_is('/error/code' => 'partner_archived');
  $t->post_ok("/api/v1/partners/$supplier/unarchive", \%h)->status_is(200)
    ->json_is('/data/is_archived' => Mojo::JSON::false);

  $t->delete_ok("/api/v1/partners/$new", \%h)->status_is(204);
  $t->get_ok("/api/v1/partners/$new")->status_is(404);
  is $db->select_value(q{SELECT count(*) FROM audit_events WHERE entity_type = 'partner' AND entity_id = ?}, $new),
    3, 'created, updated, deleted are audited';
};

done_testing;
