package StockFlow::Service::AuthService;
use Mojo::Base -base, -signatures;

use StockFlow::Error;
use StockFlow::Password qw(hash_password verify_password);

has 'users';    # StockFlow::Repository::UserRepository
has 'audit';    # StockFlow::Repository::AuditRepository

# Ismeretlen e-mail-cím esetén is lefut egy ellenőrzés egy álhash-sel, így a
# válaszidő hasonló marad, és az endpoint nem árulja el, mely címek léteznek.
has dummy_hash => sub { hash_password('stockflow-timing-equaliser') };

our %ROLE_RANK = (viewer => 1, staff => 2, admin => 3);

sub authenticate ($self, $email, $password, $ip = undef) {
  my %errors;
  $errors{email}    = 'required' unless defined $email    && length $email;
  $errors{password} = 'required' unless defined $password && length $password;
  StockFlow::Error->validation(\%errors) if %errors;

  my $user = $self->users->find_credentials_by_email($email);
  my $ok   = verify_password($password, $user ? $user->{password_hash} : $self->dummy_hash);

  unless ($ok && $user && $user->{is_active}) {
    $self->audit->record(event_type => 'auth.login_failed', payload => {email => $email},
      ip_address => $ip);
    StockFlow::Error->throw(401, 'invalid_credentials', 'Invalid e-mail or password');
  }

  delete $user->{password_hash};    # a session_version marad: a controller elmenti a sessionbe, majd eltávolítja
  $self->users->touch_last_login($user->{id});
  $self->audit->record(user_id => $user->{id}, event_type => 'auth.login', entity_type => 'user',
    entity_id => $user->{id}, ip_address => $ip);
  return $user;
}

sub role_at_least ($class, $role, $required) {
  return ($ROLE_RANK{$role // ''} // 0) >= ($ROLE_RANK{$required} // 99);
}

1;
