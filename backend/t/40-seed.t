# A demóadatok betöltése: a seed üres adatbázisba betölthető, a várt
# mennyiségű adatot hozza létre, a készletinvariánsok teljesülnek, és reset
# nélkül nem tölt be másodszor.
use Test2::V0;
use Mojo::File qw(curfile);
use lib curfile->dirname->sibling('lib')->to_string, curfile->dirname->child('lib')->to_string;
use StockFlow::Test qw(reset_database);
use StockFlow::Seed;

my $db = reset_database();
my $seed = StockFlow::Seed->new(db => $db);
ok lives { $seed->run }, 'seed loads into an empty database';

is $db->select_value('SELECT count(*) FROM users'),      3, 'three demo users';
is $db->select_value('SELECT count(*) FROM warehouses'), 3, 'three warehouses';
ok $db->select_value('SELECT count(*) FROM sales_orders') >= 30, 'order history present';

is $db->select_value(q{SELECT total_amount FROM sales_orders
                        WHERE notes = 'Irodai munkaállomások bővítése'}), '268950.00',
  'example order from the specification';

is $db->select_value(q{
  SELECT count(*) FROM stock_balances b
   WHERE quantity_reserved <> COALESCE((SELECT sum(quantity) FROM stock_reservations r
                                         WHERE r.product_id = b.product_id AND r.warehouse_id = b.warehouse_id
                                           AND r.status = 'active'), 0)}), 0,
  'reserved quantities match active reservations';

is $db->select_value(q{
  SELECT count(*) FROM sales_orders o
   WHERE o.status = 'fulfilled'
     AND (SELECT -sum(quantity) FROM stock_movements m
           WHERE m.reference_type = 'sales_order' AND m.reference_id = o.id)
      <> (SELECT sum(quantity) FROM sales_order_items i WHERE i.order_id = o.id)}), 0,
  'every fulfilled order issued exactly its quantities';

like dies { $seed->run }, qr/already contains data/, 'refuses to seed twice without reset';
ok lives { $seed->run(reset => 1) }, 'reset reseeds';

done_testing;
