package StockFlow::Command::seed;
use Mojo::Base 'Mojolicious::Command', -signatures;

use Mojo::Util qw(getopt);
use StockFlow::Seed;

has description => 'Load fictional demo data';
has usage       => <<~'EOF';
  Usage: stockflow seed [--reset]

    --reset   wipe all existing data first (development only!)

  Demo logins (password: demo1234):
    admin@stockflow.local       admin
    munkatars@stockflow.local   staff
    megtekinto@stockflow.local  viewer
  EOF

sub run ($self, @args) {
  getopt \@args, 'reset' => \my $reset;
  die "Refusing to reset data in production mode.\n" if $reset && $self->app->mode eq 'production';

  StockFlow::Seed->new(db => $self->app->db, log => sub ($msg) { say "  $msg" })->run(reset => $reset);
  say 'Demo data loaded. Log in with admin@stockflow.local / demo1234';
}

1;
