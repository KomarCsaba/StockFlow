package StockFlow::Controller::Security;
use Mojo::Base 'Mojolicious::Controller', -signatures;

use Mojo::Util qw(secure_compare);
use StockFlow::Error;
use StockFlow::Service::AuthService;

my %SAFE_METHOD = map { $_ => 1 } qw(GET HEAD OPTIONS);

# CSRF-védelem szinkronizáló tokennel: minden állapotváltoztató kérésnek az
# X-CSRF-Token fejlécben vissza kell küldenie a session CSRF-tokenjét. A token
# az aláírt, HttpOnly session cookie-ban van, a kliens a /auth/csrf vagy a
# login válaszából kapja meg; más origin nem tudja kiolvasni vagy hamisítani.
# Az összehasonlítás időállandó (secure_compare).
sub csrf_protect ($c) {
  return 1 if $SAFE_METHOD{$c->req->method};

  my $expected = $c->session('csrf_token') // '';
  my $given    = $c->req->headers->header('X-CSRF-Token') // '';
  StockFlow::Error->throw(403, 'csrf_failed', 'Missing or invalid CSRF token')
    unless length $expected && secure_compare($expected, $given);
  return 1;
}

# Betölti a bejelentkezett felhasználót a session alapján, és ellenőrzi az
# útvonalon beállított minimális szerepkört (viewer < staff < admin).
sub require_role ($c) {
  my $user_id = $c->session('user_id');
  my $user    = $user_id ? $c->repo->users->find_for_session($user_id) : undef;

  # Inaktív felhasználó, vagy a session egy jelszócsere, inaktiválás vagy
  # szerepkörváltás előtti (a session_version azóta nőtt): a session érvénytelen,
  # töröljük belőle a felhasználót, és 401-et adunk.
  unless ($user && $user->{is_active} && ($c->session('sv') // 0) == $user->{session_version}) {
    delete $c->session->{$_} for qw(user_id sv);
    StockFlow::Error->unauthorized;
  }
  delete $user->{session_version};
  $c->stash('stockflow.user' => $user);

  StockFlow::Error->forbidden
    unless StockFlow::Service::AuthService->role_at_least($user->{role}, $c->stash('min_role'));
  return 1;
}

1;
