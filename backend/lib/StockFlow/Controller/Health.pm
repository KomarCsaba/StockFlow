package StockFlow::Controller::Health;
use Mojo::Base 'Mojolicious::Controller', -signatures;

sub show ($c) {
  my $db_ok = eval { $c->db->select_value('SELECT 1') == 1 } ? 1 : 0;
  $c->render(
    status => $db_ok ? 200 : 503,
    json   => {
      status   => $db_ok ? 'ok' : 'degraded',
      database => $db_ok ? 'ok' : 'unavailable',
      version  => $StockFlow::App::VERSION,
    }
  );
}

1;
