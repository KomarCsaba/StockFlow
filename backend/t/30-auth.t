# Hitelesítés: bejelentkezés, kijelentkezés, inaktivált felhasználó azonnali
# kizárása és a szerepkörök rangsora.
use Test2::V0;
use Mojo::File qw(curfile);
use lib curfile->dirname->sibling('lib')->to_string, curfile->dirname->child('lib')->to_string;
use StockFlow::Test qw(reset_database test_app login);
use StockFlow::Password qw(hash_password);

my $db = reset_database();
my $hash = hash_password('demo1234');
$db->execute(q{INSERT INTO users (email, full_name, password_hash, role, is_active) VALUES
  ('admin@example.com',  'Admin',  ?, 'admin',  true),
  ('viewer@example.com', 'Viewer', ?, 'viewer', true),
  ('gone@example.com',   'Gone',   ?, 'staff',  false)}, $hash, $hash, $hash);

my $t = test_app();

subtest 'wrong credentials' => sub {
  my $csrf = $t->get_ok('/api/v1/auth/csrf')->tx->res->json('/csrf_token');
  for my $case (['admin@example.com', 'nope'], ['nobody@example.com', 'demo1234'], ['gone@example.com', 'demo1234']) {
    $t->post_ok('/api/v1/auth/login', {'X-CSRF-Token' => $csrf},
      json => {email => $case->[0], password => $case->[1]})
      ->status_is(401)->json_is('/error/code' => 'invalid_credentials');
  }
  is $db->select_value(q{SELECT count(*) FROM audit_events WHERE event_type = 'auth.login_failed'}), 3,
    'failed logins are audited';
};

subtest 'successful login, me, logout' => sub {
  my $csrf = login($t, 'ADMIN@example.com');    # az e-mail-cím kis- és nagybetűtől független
  $t->json_is('/user/role' => 'admin')->json_hasnt('/user/password_hash');
  ok $csrf, 'token rotated on login';

  $t->get_ok('/api/v1/auth/me')->status_is(200)
    ->json_is('/user/email' => 'admin@example.com')->json_hasnt('/user/password_hash')
    ->json_like('/user/created_at' => qr/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d+)?Z$/, 'ISO 8601 UTC timestamps');
  is ref $t->tx->res->json('/user/is_active'), 'JSON::PP::Boolean', 'is_active serialises as true';
  ok $db->select_value(q{SELECT last_login_at IS NOT NULL FROM users WHERE email = 'admin@example.com'}),
    'last_login_at updated';

  $t->post_ok('/api/v1/auth/logout', {'X-CSRF-Token' => $csrf})->status_is(204);
  $t->get_ok('/api/v1/auth/me')->status_is(401);
};

subtest 'deactivated user loses access immediately' => sub {
  login($t, 'viewer@example.com');
  $t->get_ok('/api/v1/auth/me')->status_is(200)->json_is('/user/role' => 'viewer');
  $db->execute(q{UPDATE users SET is_active = false WHERE email = 'viewer@example.com'});
  $t->get_ok('/api/v1/auth/me')->status_is(401);
};

subtest 'role ranking' => sub {
  my $auth = 'StockFlow::Service::AuthService';
  ok $auth->role_at_least('admin', 'staff'),   'admin >= staff';
  ok $auth->role_at_least('staff', 'staff'),   'staff >= staff';
  ok !$auth->role_at_least('viewer', 'staff'), 'viewer < staff';
  ok !$auth->role_at_least(undef, 'viewer'),   'anonymous has no role';
  ok !$auth->role_at_least('admin', 'bogus'),  'unknown requirement denies';
};

done_testing;
