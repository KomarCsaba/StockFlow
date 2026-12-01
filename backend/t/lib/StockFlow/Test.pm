package StockFlow::Test;
use Mojo::Base -strict, -signatures;

use Exporter qw(import);
use Mojo::File qw(curfile);
use Test2::V0 ();
use Test::Mojo;
use StockFlow::Database;
use StockFlow::Migrator;

our @EXPORT_OK = qw(test_db reset_database test_app login);

# A backend tesztek valódi PostgreSQL-adatbázison futnak. A
# STOCKFLOW_TEST_DATABASE_URL egy eldobható adatbázisra mutasson, mert a
# tesztek teljesen törlik a tartalmát.
my $URL = $ENV{STOCKFLOW_TEST_DATABASE_URL};

$ENV{STOCKFLOW_ARGON2_MEMORY} //= '1M';    # gyors hash-elés a tesztekben
$ENV{MOJO_LOG_LEVEL}          //= 'fatal';

sub test_db () {
  Test2::V0::skip_all('Set STOCKFLOW_TEST_DATABASE_URL to run database tests') unless $URL;
  return StockFlow::Database->from_url($URL);
}

# Mindent töröl, és az összes migrációt az elejéről lefuttatja.
sub reset_database ($db = test_db()) {
  $db->execute('DROP SCHEMA public CASCADE');
  $db->execute('CREATE SCHEMA public');
  StockFlow::Migrator->new(
    db        => $db,
    directory => curfile->dirname->dirname->dirname->dirname->child('migrations')->to_string,
  )->migrate;
  return $db;
}

sub test_app () {
  test_db();
  local $ENV{STOCKFLOW_DATABASE_URL} = $URL;
  my $t = Test::Mojo->new('StockFlow::App');
  $t->app->log->level($ENV{STOCKFLOW_TEST_LOG_LEVEL} // 'fatal');
  return $t;
}

# A valódi endpointokon keresztül jelentkezik be, és visszaadja a CSRF-tokent,
# amelyet a további állapotváltoztató kéréseknél küldeni kell.
sub login ($t, $email, $password = 'demo1234') {
  my $csrf = $t->get_ok('/api/v1/auth/csrf')->tx->res->json('/csrf_token');
  $t->post_ok('/api/v1/auth/login', {'X-CSRF-Token' => $csrf},
    json => {email => $email, password => $password})->status_is(200);
  return $t->tx->res->json('/csrf_token');
}

1;
