package StockFlow::Service::AuthService;
use Mojo::Base -base, -signatures;

use StockFlow::Error;
use StockFlow::Password qw(hash_password verify_password);

has 'users';    # StockFlow::Repository::UserRepository
has 'audit';    # StockFlow::Repository::AuditRepository

# Verifying against a dummy hash for unknown e-mails keeps the response time
# similar, so the endpoint does not reveal which addresses exist.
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

  delete $user->{password_hash};    # session_version stays: the controller stores it, then drops it
  $self->users->touch_last_login($user->{id});
  $self->audit->record(user_id => $user->{id}, event_type => 'auth.login', entity_type => 'user',
    entity_id => $user->{id}, ip_address => $ip);
  return $user;
}

sub role_at_least ($class, $role, $required) {
  return ($ROLE_RANK{$role // ''} // 0) >= ($ROLE_RANK{$required} // 99);
}

1;
