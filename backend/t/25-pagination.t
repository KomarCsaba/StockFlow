# Lapozás: az utolsó oldalon túli kérés is a valós összesen értéket adja vissza
# minden listázó endpointon.
use Test2::V0;
use Mojo::File qw(curfile);
use lib curfile->dirname->sibling('lib')->to_string, curfile->dirname->child('lib')->to_string;
use StockFlow::Test qw(reset_database test_app login);
use StockFlow::Seed;

my $db = reset_database();
StockFlow::Seed->new(db => $db)->run;
my $t = test_app();
login($t, 'megtekinto@stockflow.local');
my $bud = $db->select_value(q{SELECT id FROM warehouses WHERE code = 'BUD'});

# Az utolsó utáni oldal nem ad vissza sort, de a valós összesen értéket igen, így a
# felület „0 / N” állapotot mutathat és visszalapozhat, ahelyett hogy üres listát jelezne.
for my $list ('/products', '/partners', '/orders', '/stock/movements', "/warehouses/$bud/stock",
              '/stock/movements?q=Rendel', '/products?q=logitech') {
  my $sep = $list =~ /\?/ ? '&' : '?';
  my $first = $t->get_ok("/api/v1$list${sep}per_page=5")->status_is(200)->tx->res->json('/meta/total');
  ok $first > 0, "$list has results";
  $t->get_ok("/api/v1$list${sep}per_page=5&page=9999")->status_is(200)
    ->json_is('/data' => [])->json_is('/meta/total' => $first, "$list: total survives an empty page");
}

done_testing;
