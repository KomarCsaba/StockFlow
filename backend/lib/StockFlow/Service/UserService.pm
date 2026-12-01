package StockFlow::Service::UserService;
use Mojo::Base -base, -signatures;

use StockFlow::Error;
use StockFlow::Password qw(hash_password verify_password);
use StockFlow::Validator qw(validate);

# User administration (admin only) and the user's own profile.
#
# Rules:
# - There is always at least one active admin: the last one cannot be
#   demoted or deactivated (checked under a lock on the admin rows).
# - Admins cannot demote or deactivate themselves; another admin must.
# - Password policy: 10-200 characters, not the e-mail address, and a
#   change needs the current password.
# - A password change, deactivation or role change revokes the user's
#   other sessions (session_version is bumped; see Controller::Security).

has 'db';
has 'users';   # StockFlow::Repository::UserRepository
has 'audit';

my @ROLES = qw(admin staff viewer);

sub list ($self, %q) { $self->users->search(%q) }

sub create ($self, $input, $actor) {
  my $data = validate($input, {
    email     => {type => 'email', required => 1},
    full_name => {type => 'string', required => 1, max => 120},
    role      => {type => 'enum', values => \@ROLES, default => 'viewer'},
    password  => {type => 'string', required => 1, max => 200},
  });
  $data->{password} = $input->{password};    # untrimmed: login compares the raw string
  $self->_check_password($data->{password}, $data->{email}, 'password');

  my $user = $self->db->txn(sub {
    StockFlow::Error->conflict('email_taken', 'A user with this e-mail already exists', {email => 'taken'})
      if $self->users->email_taken($data->{email});
    my $u = $self->users->create(%$data, password_hash => hash_password($data->{password}));
    $self->_audit($actor, 'user.created', $u->{id}, {email => $u->{email}, role => $u->{role}});
    return $u;
  });
  return $user;
}

sub update ($self, $id, $input, $actor) {
  my $data = validate($input, {
    email     => {type => 'email', required => 1},
    full_name => {type => 'string', required => 1, max => 120},
    role      => {type => 'enum', values => \@ROLES, required => 1},
    is_active => {type => 'bool', required => 1},
  }, partial => 1);

  return $self->db->txn(sub {
    # Admin rows first (fixed order), then the target: the same order in
    # every request, so two admins demoting each other can't deadlock.
    my $admins  = $self->users->lock_active_admins;
    my $current = $self->users->lock($id) or StockFlow::Error->not_found('User not found');

    my %changes = map { $_ => $data->{$_} } grep {
      my $old = $current->{$_};
      $old = $old ? 1 : 0 if $_ eq 'is_active';
      ($old // '') ne ($data->{$_} // '');
    } keys %$data;
    return $self->users->find_by_id($id) unless %changes;

    my $loses_admin = $current->{role} eq 'admin' && $current->{is_active}
      && (($changes{role} // 'admin') ne 'admin' || (exists $changes{is_active} && !$changes{is_active}));
    if ($loses_admin && $id == $actor->{user_id}) {
      StockFlow::Error->conflict('cannot_demote_self',
        'You cannot remove your own admin rights or deactivate yourself; ask another admin');
    }
    StockFlow::Error->conflict('last_admin', 'At least one active admin must remain')
      if $loses_admin && @$admins <= 1;
    if (exists $changes{is_active} && !$changes{is_active} && $id == $actor->{user_id}) {
      StockFlow::Error->conflict('cannot_demote_self', 'You cannot deactivate yourself');
    }
    StockFlow::Error->conflict('email_taken', 'A user with this e-mail already exists', {email => 'taken'})
      if exists $changes{email} && $self->users->email_taken($changes{email}, $id);

    $self->users->update($id, \%changes);
    $self->users->bump_session_version($id) if exists $changes{role} || exists $changes{is_active};
    $self->_audit($actor, 'user.updated', $id,
      {changes => {map { $_ => {old => $current->{$_}, new => $changes{$_}} } keys %changes}});
    return $self->users->find_by_id($id);
  });
}

# Admin sets a new password for someone else (e.g. forgotten password).
sub reset_password ($self, $id, $input, $actor) {
  my $data = validate($input, {password => {type => 'string', required => 1, max => 200}});
  $data->{password} = $input->{password};
  $self->db->txn(sub {
    my $user = $self->users->lock($id) or StockFlow::Error->not_found('User not found');
    $self->_check_password($data->{password}, $user->{email}, 'password');
    $self->users->set_password($id, hash_password($data->{password}));
    $self->users->bump_session_version($id);
    $self->_audit($actor, 'user.password_reset', $id, {});
  });
  return;
}

sub update_profile ($self, $input, $actor) {
  my $data = validate($input, {full_name => {type => 'string', required => 1, max => 120}}, partial => 1);
  $self->db->txn(sub {
    my $current = $self->users->lock($actor->{user_id});
    $self->users->update($actor->{user_id}, $data);
    $self->_audit($actor, 'user.profile_updated', $actor->{user_id},
      {changes => {full_name => {old => $current->{full_name}, new => $data->{full_name}}}});
  });
  return $self->users->find_by_id($actor->{user_id});
}

# Returns the new session version so the caller can keep its own session.
sub change_password ($self, $input, $actor) {
  my $data = validate($input, {
    current_password => {type => 'string', required => 1, max => 200},
    new_password     => {type => 'string', required => 1, max => 200},
  });
  $data->{$_} = $input->{$_} for qw(current_password new_password);
  return $self->db->txn(sub {
    my $user = $self->users->lock($actor->{user_id});
    StockFlow::Error->validation({current_password => 'wrong_password'}, 'The current password is not correct')
      unless verify_password($data->{current_password}, $user->{password_hash});
    $self->_check_password($data->{new_password}, $user->{email}, 'new_password');
    StockFlow::Error->validation({new_password => 'same_as_current'})
      if $data->{new_password} eq $data->{current_password};

    $self->users->set_password($user->{id}, hash_password($data->{new_password}));
    my $version = $self->users->bump_session_version($user->{id});
    $self->_audit($actor, 'user.password_changed', $user->{id}, {});
    return $version;
  });
}

sub _check_password ($self, $password, $email, $field) {
  StockFlow::Error->validation({$field => 'too_short'}) if length $password < 10;
  StockFlow::Error->validation({$field => 'same_as_email'}) if lc $password eq lc($email // '');
}

sub _audit ($self, $actor, $event, $id, $payload) {
  $self->audit->record(user_id => $actor->{user_id}, ip_address => $actor->{ip},
    event_type => $event, entity_type => 'user', entity_id => $id, payload => $payload);
}

1;
