package StockFlow::Controller::Auth;
use Mojo::Base 'Mojolicious::Controller', -signatures;

use Mojo::Util qw(b64_encode);
use StockFlow::Password qw(random_bytes);

sub csrf ($c) {
  $c->render(json => {csrf_token => $c->_csrf_token});
}

sub login ($c) {
  my $body = $c->json_body;
  my $user = $c->service->auth->authenticate($body->{email}, $body->{password},
    $c->tx->remote_address);

  $c->session(user_id => $user->{id}, sv => delete $user->{session_version});
  $c->session(csrf_token => _new_token());    # jogosultságváltáskor új CSRF-token
  $c->render(json => {user => $user, csrf_token => $c->session('csrf_token')});
}

sub logout ($c) {
  if (my $user_id = $c->session('user_id')) {
    $c->repo->audit->record(user_id => $user_id, event_type => 'auth.logout',
      ip_address => $c->tx->remote_address);
  }
  $c->session(expires => 1);
  $c->rendered(204);
}

sub me ($c) {
  $c->render(json => {user => $c->current_user});
}

sub update_me ($c) {
  $c->render(json => {user => $c->service->users->update_profile($c->json_body, $c->actor)});
}

# Minden más sessiont érvénytelenít; ez a session az új verzió eltárolásával
# érvényes marad.
sub change_password ($c) {
  my $version = $c->service->users->change_password($c->json_body, $c->actor);
  $c->session(sv => $version);
  $c->rendered(204);
}

sub _csrf_token ($c) {
  return $c->session('csrf_token') // $c->session(csrf_token => _new_token())->session('csrf_token');
}

sub _new_token () {
  my $bytes = random_bytes(32);
  (my $token = b64_encode($bytes, '')) =~ tr{+/=}{-_}d;
  return $token;
}

1;
