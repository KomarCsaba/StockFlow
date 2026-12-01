# Az API általános viselkedése: health check, JSON 404, CSRF-védelem,
# hibás kéréstörzsek kezelése és a session cookie biztonsági beállításai.
use Test2::V0;
use Mojo::File qw(curfile);
use lib curfile->dirname->sibling('lib')->to_string, curfile->dirname->child('lib')->to_string;
use StockFlow::Test qw(reset_database test_app);

reset_database();
my $t = test_app();

$t->get_ok('/api/v1/health')->status_is(200)
  ->json_is('/status' => 'ok')->json_is('/database' => 'ok')->json_has('/version');

$t->get_ok('/api/v1/does-not-exist')->status_is(404)
  ->json_is('/error/code' => 'not_found')->json_has('/error/message');

$t->get_ok('/api/v1/auth/me')->status_is(401)->json_is('/error/code' => 'unauthorized');

subtest 'state-changing requests need a CSRF token' => sub {
  $t->post_ok('/api/v1/auth/login', json => {email => 'a', password => 'b'})
    ->status_is(403)->json_is('/error/code' => 'csrf_failed');
  $t->post_ok('/api/v1/auth/login', {'X-CSRF-Token' => 'forged'}, json => {})
    ->status_is(403)->json_is('/error/code' => 'csrf_failed');
};

subtest 'malformed bodies get a 400/422 JSON error' => sub {
  my $csrf = $t->get_ok('/api/v1/auth/csrf')->status_is(200)->tx->res->json('/csrf_token');
  ok length $csrf >= 40, 'token looks random enough';

  $t->post_ok('/api/v1/auth/login', {'X-CSRF-Token' => $csrf, 'Content-Type' => 'application/json'}, '[1,2')
    ->status_is(400)->json_is('/error/code' => 'bad_request');
  $t->post_ok('/api/v1/auth/login', {'X-CSRF-Token' => $csrf}, json => {})
    ->status_is(422)->json_is('/error/code' => 'validation_failed')
    ->json_is('/error/details/email' => 'required')->json_is('/error/details/password' => 'required');
};

subtest 'session cookie flags' => sub {
  my $cookie = $t->get_ok('/api/v1/auth/csrf')->tx->res->headers->set_cookie;
  like $cookie, qr/stockflow_session=/, 'named session cookie';
  like $cookie, qr/HttpOnly/i,          'HttpOnly';
  like $cookie, qr/SameSite=Lax/i,      'SameSite=Lax';
};

done_testing;
