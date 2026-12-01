# Felhasználókezelés: csak admin kezelhet felhasználót, sessionök
# visszavonása jelszócserénél, inaktiválásnál és szerepkörváltásnál, valamint
# az „utolsó admin” védelme.
use Test2::V0;
use experimental qw(signatures);
use Mojo::File qw(curfile);
use lib curfile->dirname->sibling('lib')->to_string, curfile->dirname->child('lib')->to_string;
use Test::Mojo;
use StockFlow::Test qw(reset_database test_app login);
use StockFlow::Seed;

my $db = reset_database();
StockFlow::Seed->new(db => $db)->run;
my $t = test_app();
sub try_login ($t, $email, $password) {
  my $csrf = $t->get_ok('/api/v1/auth/csrf')->tx->res->json('/csrf_token');
  return $t->post_ok('/api/v1/auth/login', {'X-CSRF-Token' => $csrf},
    json => {email => $email, password => $password})->tx->res->code;
}

my %uid = map { $_->{role} => $_->{id} } @{$db->select_all('SELECT id, role FROM users')};

subtest 'only admins manage users' => sub {
  my $csrf = login($t, 'munkatars@stockflow.local');
  $t->get_ok('/api/v1/users')->status_is(403);
  $t->post_ok('/api/v1/users', {'X-CSRF-Token' => $csrf}, json => {})->status_is(403);
  login($t, 'megtekinto@stockflow.local');
  $t->get_ok('/api/v1/users')->status_is(403);
};

my $csrf = login($t, 'admin@stockflow.local');
my $h = {'X-CSRF-Token' => $csrf};

subtest 'list' => sub {
  $t->get_ok('/api/v1/users')->status_is(200)->json_has('/data/2/email')->json_hasnt('/data/0/password_hash')
    ->json_hasnt('/data/0/session_version');
  $t->get_ok('/api/v1/users?q=munkatars')->status_is(200)->json_is('/data/0/role' => 'staff');
  is scalar @{$t->tx->res->json('/data')}, 1;
};

my $new_id;
subtest 'create' => sub {
  $t->post_ok('/api/v1/users', $h, json => {email => 'uj@stockflow.local', full_name => 'Új Kolléga', password => 'rovid'})
    ->status_is(422)->json_is('/error/details/password' => 'too_short');
  $t->post_ok('/api/v1/users', $h, json => {email => 'uj@stockflow.local', full_name => 'Új Kolléga',
    password => 'UJ@stockflow.local'})->status_is(422)->json_is('/error/details/password' => 'same_as_email');
  $t->post_ok('/api/v1/users', $h, json => {email => 'MUNKATARS@stockflow.local', full_name => 'X', password => 'hosszujelszo1'})
    ->status_is(409)->json_is('/error/code' => 'email_taken');
  $t->post_ok('/api/v1/users', $h, json => {email => 'uj@stockflow.local', full_name => 'Új Kolléga', role => 'staff',
    password => ' szóközös jelszó '})->status_is(201)->json_is('/data/role' => 'staff')->json_hasnt('/data/password_hash');
  $new_id = $t->tx->res->json('/data/id');

  # A jelszót pontosan úgy tároljuk, ahogy begépelték, a szóközökkel együtt.
  my $u = Test::Mojo->new($t->app);
  is try_login($u, 'uj@stockflow.local', 'szóközös jelszó'), 401;
  is try_login($u, 'uj@stockflow.local', ' szóközös jelszó '), 200;
};

subtest 'role change and deactivation end existing sessions' => sub {
  my $u = Test::Mojo->new($t->app);
  is try_login($u, 'uj@stockflow.local', ' szóközös jelszó '), 200;
  $u->get_ok('/api/v1/auth/me')->status_is(200)->json_is('/user/role' => 'staff');

  $t->patch_ok("/api/v1/users/$new_id", $h, json => {role => 'viewer'})->status_is(200)->json_is('/data/role' => 'viewer');
  $u->get_ok('/api/v1/auth/me')->status_is(401, 'old session no longer valid after a role change');

  is try_login($u, 'uj@stockflow.local', ' szóközös jelszó '), 200;
  $t->patch_ok("/api/v1/users/$new_id", $h, json => {is_active => \0})->status_is(200);
  ok !$t->tx->res->json('/data/is_active'), 'deactivated';
  $u->get_ok('/api/v1/auth/me')->status_is(401);
  is try_login($u, 'uj@stockflow.local', ' szóközös jelszó '), 401;

  $t->patch_ok("/api/v1/users/$new_id", $h, json => {is_active => \1})->status_is(200);
  # Önmagában a névváltoztatás senkit nem léptet ki.
  is try_login($u, 'uj@stockflow.local', ' szóközös jelszó '), 200;
  $t->patch_ok("/api/v1/users/$new_id", $h, json => {full_name => 'Új Kolléga Ildikó'})->status_is(200);
  $u->get_ok('/api/v1/auth/me')->status_is(200)->json_is('/user/full_name' => 'Új Kolléga Ildikó');
};

subtest 'admin safeguards' => sub {
  $t->patch_ok("/api/v1/users/$uid{admin}", $h, json => {role => 'staff'})->status_is(409)
    ->json_is('/error/code' => 'cannot_demote_self');
  $t->patch_ok("/api/v1/users/$uid{admin}", $h, json => {is_active => \0})->status_is(409);

  # Valakit adminná teszünk, ezután a második admin lefokozhatja az elsőt; az utolsót soha.
  $t->patch_ok("/api/v1/users/$new_id", $h, json => {role => 'admin'})->status_is(200);
  my $second = Test::Mojo->new($t->app);
  my $c2 = login($second, 'uj@stockflow.local', ' szóközös jelszó ');
  $second->patch_ok("/api/v1/users/$uid{admin}", {'X-CSRF-Token' => $c2}, json => {role => 'staff'})->status_is(200);
  $t->get_ok('/api/v1/users')->status_is(401, 'the demoted admin was logged out');
  $second->patch_ok("/api/v1/users/$new_id", {'X-CSRF-Token' => $c2}, json => {role => 'staff'})->status_is(409)
    ->json_is('/error/code' => 'cannot_demote_self');
  is $db->select_value(q{SELECT count(*) FROM users WHERE role = 'admin' AND is_active}), 1, 'one admin remains';

  # Visszaadjuk az admin jogot, hogy a fájl többi része a korábbi állapotból fusson.
  $second->patch_ok("/api/v1/users/$uid{admin}", {'X-CSRF-Token' => $c2}, json => {role => 'admin'})->status_is(200);
  $csrf = login($t, 'admin@stockflow.local');
  $h = {'X-CSRF-Token' => $csrf};
  $t->patch_ok("/api/v1/users/$new_id", $h, json => {role => 'viewer'})->status_is(200);
  $t->patch_ok('/api/v1/users/999999', $h, json => {role => 'viewer'})->status_is(404);
};

subtest 'last admin cannot be removed even by a direct service call' => sub {
  require StockFlow::Service::UserService;
  require StockFlow::Repository::UserRepository;
  require StockFlow::Repository::AuditRepository;
  my $svc = StockFlow::Service::UserService->new(db => $db, users => StockFlow::Repository::UserRepository->new(db => $db),
    audit => StockFlow::Repository::AuditRepository->new(db => $db));
  like dies { $svc->update($uid{admin}, {role => 'staff'}, {user_id => $uid{staff}}) },
    qr/At least one active admin/, 'last_admin';
};

subtest 'own profile and password' => sub {
  my $u = Test::Mojo->new($t->app);
  my $c = login($u, 'munkatars@stockflow.local');
  my $other = Test::Mojo->new($t->app);
  login($other, 'munkatars@stockflow.local');

  $u->patch_ok('/api/v1/auth/me', {'X-CSRF-Token' => $c}, json => {full_name => 'Nagy Péter Pál'})->status_is(200)
    ->json_is('/user/full_name' => 'Nagy Péter Pál');
  $u->patch_ok('/api/v1/auth/me', {'X-CSRF-Token' => $c}, json => {role => 'admin'})->status_is(422, 'role is not self-service');

  $u->post_ok('/api/v1/auth/password', {'X-CSRF-Token' => $c}, json => {current_password => 'rossz', new_password => 'ujjelszo-12345'})
    ->status_is(422)->json_is('/error/details/current_password' => 'wrong_password');
  $u->post_ok('/api/v1/auth/password', {'X-CSRF-Token' => $c}, json => {current_password => 'demo1234', new_password => 'rovid'})
    ->status_is(422)->json_is('/error/details/new_password' => 'too_short');
  $u->post_ok('/api/v1/auth/password', {'X-CSRF-Token' => $c}, json => {current_password => 'demo1234', new_password => 'ujjelszo-12345'})
    ->status_is(204);

  $u->get_ok('/api/v1/auth/me')->status_is(200, 'this session survives');
  $other->get_ok('/api/v1/auth/me')->status_is(401, 'other sessions are revoked');
  is try_login($other, 'munkatars@stockflow.local', 'demo1234'), 401;
  is try_login($other, 'munkatars@stockflow.local', 'ujjelszo-12345'), 200;

  # Az admin általi jelszóvisszaállítás is visszavonja a felhasználó sessionjeit.
  $t->post_ok("/api/v1/users/$uid{staff}/password", $h, json => {password => 'admin-adta-jelszo'})->status_is(204);
  $u->get_ok('/api/v1/auth/me')->status_is(401);

  is [map { $_->{event_type} } @{$db->select_all(q{SELECT event_type FROM audit_events
      WHERE entity_type = 'user' AND entity_id = ? AND event_type LIKE 'user.%' ORDER BY id}, $uid{staff})}],
    [qw(user.profile_updated user.password_changed user.password_reset)], 'audited';
};

done_testing;
