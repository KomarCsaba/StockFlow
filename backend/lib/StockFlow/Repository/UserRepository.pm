package StockFlow::Repository::UserRepository;
use Mojo::Base -base, -signatures;

has 'db';

my $PUBLIC_COLUMNS = 'id, email, full_name, role, is_active, last_login_at, created_at';

sub find_by_id ($self, $id) {
  return $self->db->select_one("SELECT $PUBLIC_COLUMNS FROM users WHERE id = ?", $id);
}

# Includes password_hash: only for authentication, never rendered.
sub find_credentials_by_email ($self, $email) {
  return $self->db->select_one(
    "SELECT $PUBLIC_COLUMNS, password_hash FROM users WHERE lower(email) = lower(?)", $email);
}

sub create ($self, %user) {
  return $self->db->select_one(
    "INSERT INTO users (email, full_name, password_hash, role)
     VALUES (?, ?, ?, ?) RETURNING $PUBLIC_COLUMNS",
    @user{qw(email full_name password_hash role)}
  );
}

sub touch_last_login ($self, $id) {
  $self->db->execute('UPDATE users SET last_login_at = now() WHERE id = ?', $id);
}

1;
