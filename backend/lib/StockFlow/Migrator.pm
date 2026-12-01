package StockFlow::Migrator;
use Mojo::Base -base, -signatures;

use Mojo::File qw(path);

# A számozott, sima SQL-migrációkat (NNN_nev.sql) sorrendben futtatja. Minden
# migráció saját tranzakcióban fut, és bekerül a schema_migrations táblába.
# Az advisory lock megakadályozza, hogy két folyamat (pl. két egyszerre induló
# konténer) egyszerre migrálja ugyanazt az adatbázist.

use constant LOCK_KEY => 4_242_001;

has 'db';
has 'directory';

sub available ($self) {
  return path($self->directory)->list->grep(qr/\/\d{3}_[a-z0-9_]+\.sql$/)
    ->sort(sub { $a->basename cmp $b->basename })->to_array;
}

sub applied ($self) {
  $self->_ensure_table;
  my $rows = $self->db->select_all('SELECT version FROM schema_migrations ORDER BY version');
  return {map { $_->{version} => 1 } @$rows};
}

sub pending ($self) {
  my $applied = $self->applied;
  return [grep { !$applied->{_version($_)} } @{$self->available}];
}

sub migrate ($self, $log = sub { }) {
  my $db  = $self->db;
  my $dbh = $db->dbh;
  $dbh->do('SELECT pg_advisory_lock(?)', undef, LOCK_KEY);

  my @done;
  my $ok = eval {
    for my $file (@{$self->pending}) {
      my $version = _version($file);
      $db->txn(sub ($dbh) {
        $dbh->do($file->slurp('UTF-8'));
        $dbh->do('INSERT INTO schema_migrations (version) VALUES (?)', undef, $version);
      });
      $log->("applied $version");
      push @done, $version;
    }
    1;
  };
  my $err = $@;
  $dbh->do('SELECT pg_advisory_unlock(?)', undef, LOCK_KEY);
  die $err unless $ok;
  return \@done;
}

sub _ensure_table ($self) {
  $self->db->execute(<<~'SQL');
    CREATE TABLE IF NOT EXISTS schema_migrations (
        version     TEXT        PRIMARY KEY,
        applied_at  TIMESTAMPTZ NOT NULL DEFAULT now()
    )
    SQL
}

sub _version ($file) { $file->basename('.sql') }

1;
