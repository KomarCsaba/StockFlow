package StockFlow::Command::migrate;
use Mojo::Base 'Mojolicious::Command', -signatures;

use Mojo::Util qw(getopt);
use StockFlow::Migrator;

has description => 'Apply pending SQL migrations';
has usage       => <<~'EOF';
  Usage: stockflow migrate [--status]

    --status   list applied and pending migrations without applying them
  EOF

sub run ($self, @args) {
  getopt \@args, 'status' => \my $status;
  my $app      = $self->app;
  my $migrator = StockFlow::Migrator->new(db => $app->db, directory => $app->config->{migrations_dir});

  if ($status) {
    my $applied = $migrator->applied;
    for my $file (@{$migrator->available}) {
      my $v = $file->basename('.sql');
      printf "%-8s %s\n", ($applied->{$v} ? 'applied' : 'pending'), $v;
    }
    return;
  }

  my $done = $migrator->migrate(sub ($msg) { say $msg });
  say @$done ? 'Migrations complete.' : 'Database is up to date.';
}

1;
