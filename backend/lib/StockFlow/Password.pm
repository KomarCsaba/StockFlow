package StockFlow::Password;
use Mojo::Base -strict, -signatures;

use Crypt::Argon2 qw(argon2id_pass argon2_verify);
use Exporter qw(import);

our @EXPORT_OK = qw(hash_password verify_password random_bytes);

# Argon2id mérsékelt költségparaméterekkel. A tesztek a STOCKFLOW_ARGON2_MEMORY
# változóval csökkenthetik a memóriaköltséget, hogy a tesztkészlet gyors maradjon.
sub hash_password ($plain) {
  my $salt   = random_bytes(16);
  my $memory = $ENV{STOCKFLOW_ARGON2_MEMORY} // '64M';
  return argon2id_pass($plain, $salt, 3, $memory, 1, 32);
}

sub verify_password ($plain, $encoded) {
  return 0 unless defined $plain && defined $encoded && length $encoded;
  return eval { argon2_verify($encoded, $plain) } ? 1 : 0;
}

sub random_bytes ($n) {
  open my $fh, '<:raw', '/dev/urandom' or die "Cannot open /dev/urandom: $!";
  read($fh, my $bytes, $n) == $n or die 'Short read from /dev/urandom';
  return $bytes;
}

1;
