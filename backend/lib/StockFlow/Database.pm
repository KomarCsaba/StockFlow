package StockFlow::Database;
use Mojo::Base -base, -signatures;

use Carp qw(croak);
use DBI;
use Mojo::JSON ();
use Mojo::URL;
use Scalar::Util qw(blessed);

# Thin wrapper around a DBI handle.
#  * one connection per process (reconnects after fork, e.g. under hypnotoad)
#  * txn() runs a block in a transaction and always commits or rolls back
#  * no ORM: repositories write plain, parameterised SQL

has 'dsn';
has 'username';
has 'password';

sub from_url ($class, $url) {
  croak 'Database URL is required' unless $url;
  my $u = Mojo::URL->new($url);
  croak "Unsupported database URL scheme: " . ($u->scheme // '')
    unless ($u->scheme // '') =~ /^postgres(?:ql)?$/;

  my $dbname = $u->path->parts->[0] // croak 'Database name missing from URL';
  my $dsn    = "dbi:Pg:dbname=$dbname";
  $dsn .= ';host=' . $u->host if length($u->host // '');
  $dsn .= ';port=' . $u->port if $u->port;

  my ($user, $pass) = split /:/, ($u->userinfo // ''), 2;
  return $class->new(dsn => $dsn, username => $user, password => $pass);
}

sub dbh ($self) {
  my $dbh = $self->{dbh};
  return $dbh if $dbh && $self->{pid} == $$ && $dbh->{Active};

  # Never reuse a handle inherited from a parent process.
  $dbh->{InactiveDestroy} = 1 if $dbh && $self->{pid} != $$;

  $self->{dbh} = DBI->connect(
    $self->dsn, $self->username, $self->password,
    {
      AutoCommit     => 1,
      RaiseError     => 1,
      PrintError     => 0,
      ShowErrorStatement => 1,
      pg_enable_utf8 => 1,
    }
  );
  $self->{dbh}->do(q{SET TIME ZONE 'UTC'});
  $self->{dbh}->do(q{SET client_min_messages TO warning});
  $self->{pid} = $$;
  return $self->{dbh};
}

sub disconnect ($self) {
  if (my $dbh = delete $self->{dbh}) { $dbh->disconnect if $self->{pid} == $$ }
}

# Run $cb inside a transaction. Nested calls join the outer transaction,
# so a service can call another service without breaking atomicity.
sub txn ($self, $cb) {
  my $dbh = $self->dbh;
  return $cb->($dbh) unless $dbh->{AutoCommit};

  $dbh->begin_work;
  my @result;
  my $ok = eval { @result = $cb->($dbh); $dbh->commit; 1 };
  unless ($ok) {
    my $err = $@;
    eval { $dbh->rollback };
    die $err;
  }
  return wantarray ? @result : $result[0];
}

# Convenience helpers -------------------------------------------------------

sub select_one ($self, $sql, @bind) {
  return $self->select_all($sql, @bind)->[0];
}

# Rows come back JSON-ready: booleans become JSON true/false and timestamps
# ISO 8601 (UTC). NUMERIC stays a string on purpose, so money never passes
# through a binary float.
sub select_all ($self, $sql, @bind) {
  my $sth = $self->dbh->prepare($sql);
  $sth->execute(@bind);
  my $rows = $sth->fetchall_arrayref({});
  _inflate($sth, $rows) if @$rows;
  return $rows;
}

sub _inflate ($sth, $rows) {
  my %convert;
  my ($names, $types) = ($sth->{NAME}, $sth->{pg_type});
  for my $i (0 .. $#$names) {
    if    ($types->[$i] eq 'bool')        { $convert{$names->[$i]} = \&_bool }
    elsif ($types->[$i] eq 'timestamptz') { $convert{$names->[$i]} = \&_timestamp }
  }
  return unless %convert;
  for my $row (@$rows) {
    for my $col (keys %convert) {
      $row->{$col} = $convert{$col}->($row->{$col}) if defined $row->{$col};
    }
  }
}

sub _bool ($v) { $v ? Mojo::JSON::true : Mojo::JSON::false }

sub _timestamp ($v) {
  $v =~ s/ /T/;
  $v =~ s/\+00(?::00)?$/Z/;
  return $v;
}

sub select_value ($self, $sql, @bind) {
  my ($value) = $self->dbh->selectrow_array($sql, undef, @bind);
  return $value;
}

sub execute ($self, $sql, @bind) {
  return $self->dbh->do($sql, undef, @bind);
}

# SQLSTATE of the last error, useful for mapping constraint violations.
sub sqlstate ($self) { $self->dbh->state }

1;
