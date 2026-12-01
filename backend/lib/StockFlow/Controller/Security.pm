package StockFlow::Controller::Security;
use Mojo::Base 'Mojolicious::Controller', -signatures;

use Mojo::Util qw(secure_compare);
use StockFlow::Error;
use StockFlow::Service::AuthService;

my %SAFE_METHOD = map { $_ => 1 } qw(GET HEAD OPTIONS);

# Double-submit style CSRF check: state-changing requests must echo the
# session's CSRF token in the X-CSRF-Token header. The token lives in the
# signed, HttpOnly session cookie, so another origin cannot read or forge it.
sub csrf_protect ($c) {
  return 1 if $SAFE_METHOD{$c->req->method};

  my $expected = $c->session('csrf_token') // '';
  my $given    = $c->req->headers->header('X-CSRF-Token') // '';
  StockFlow::Error->throw(403, 'csrf_failed', 'Missing or invalid CSRF token')
    unless length $expected && secure_compare($expected, $given);
  return 1;
}

# Loads the signed-in user from the session and checks the minimum role
# configured on the route (viewer < staff < admin).
sub require_role ($c) {
  my $user_id = $c->session('user_id');
  my $user    = $user_id ? $c->repo->users->find_for_session($user_id) : undef;

  # Inactive user, or the session predates a password change, deactivation
  # or role change (session_version moved on): the session is dead.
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
