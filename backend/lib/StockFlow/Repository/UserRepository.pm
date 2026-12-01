package StockFlow::Repository::UserRepository;
use Mojo::Base -base, -signatures;

has 'db';

my $PUBLIC_COLUMNS = 'id, email, full_name, role, is_active, last_login_at, created_at';

sub find_by_id ($self, $id) {
  return $self->db->select_one("SELECT $PUBLIC_COLUMNS FROM users WHERE id = ?", $id);
}

# A session_version mezőt is visszaadja a kérésenkénti session-ellenőrzéshez;
# ez a mező nem kerül ki a válaszba.
sub find_for_session ($self, $id) {
  return $self->db->select_one("SELECT $PUBLIC_COLUMNS, session_version FROM users WHERE id = ?", $id);
}

sub lock ($self, $id) {
  return $self->db->select_one("SELECT $PUBLIC_COLUMNS, password_hash, session_version FROM users WHERE id = ? FOR UPDATE", $id);
}

our %SORTABLE = (full_name => 'lower(full_name)', email => 'lower(email)', role => 'role',
  last_login_at => 'last_login_at', created_at => 'created_at');

# Szűrők (%f): q, role, status (active|inactive|all), sort, order
sub search ($self, %f) {
  my (@where, @bind);
  if (length($f{q} // '')) {
    my $like = '%' . ($f{q} =~ s/([\\%_])/\\$1/gr) . '%';
    push @where, '(full_name ILIKE ? OR email ILIKE ?)';
    push @bind, $like, $like;
  }
  if ($f{role}) { push @where, 'role = ?'; push @bind, $f{role} }
  if (($f{status} // 'all') ne 'all') { push @where, 'is_active = ?'; push @bind, $f{status} eq 'active' ? 1 : 0 }
  my $where = @where ? 'WHERE ' . join(' AND ', @where) : '';
  my $sort  = $SORTABLE{$f{sort} // 'full_name'} // 'lower(full_name)';
  my $dir   = ($f{order} // 'asc') eq 'desc' ? 'DESC' : 'ASC';
  return $self->db->select_all(
    "SELECT $PUBLIC_COLUMNS FROM users $where ORDER BY is_active DESC, $sort $dir NULLS LAST, id", @bind);
}

# Az aktív adminok zárolva (id szerinti sorrendben): az „utolsó admin nem
# távolítható el” ellenőrzésnek stabil halmazt kell látnia, amíg dönt.
sub lock_active_admins ($self) {
  return $self->db->select_all(q{SELECT id FROM users WHERE role = 'admin' AND is_active ORDER BY id FOR UPDATE});
}

sub email_taken ($self, $email, $except_id = 0) {
  return $self->db->select_value('SELECT EXISTS (SELECT 1 FROM users WHERE lower(email) = lower(?) AND id <> ?)',
    $email, $except_id) ? 1 : 0;
}

sub update ($self, $id, $changes) {
  my @cols = sort keys %$changes;
  return unless @cols;
  $self->db->execute('UPDATE users SET ' . join(', ', map {"$_ = ?"} @cols) . ' WHERE id = ?',
    @{$changes}{@cols}, $id);
}

sub set_password ($self, $id, $hash) {
  $self->db->execute('UPDATE users SET password_hash = ? WHERE id = ?', $hash, $id);
}

sub bump_session_version ($self, $id) {
  return $self->db->select_value(
    'UPDATE users SET session_version = session_version + 1 WHERE id = ? RETURNING session_version', $id);
}

# A password_hash-t is tartalmazza: csak hitelesítéshez, soha nem kerül a válaszba.
sub find_credentials_by_email ($self, $email) {
  return $self->db->select_one(
    "SELECT $PUBLIC_COLUMNS, password_hash, session_version FROM users WHERE lower(email) = lower(?)", $email);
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
