# Füstteszt: minden lib/ alatti modul hiba nélkül betölthető.
use Test2::V0;
use Mojo::File qw(curfile);
use lib curfile->dirname->sibling('lib')->to_string;

my $lib = curfile->dirname->sibling('lib');
my @modules = $lib->list_tree->grep(qr/\.pm$/)->map(sub {
  my $m = $_->to_rel($lib)->to_string;
  $m =~ s{/}{::}g;
  $m =~ s/\.pm$//;
  $m;
})->sort->each;

ok(eval "require $_; 1", "load $_") or diag $@ for @modules;
done_testing;
