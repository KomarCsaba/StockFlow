package StockFlow::CSV;
use Mojo::Base -strict, -signatures;

use Carp qw(croak);
use Exporter qw(import);
use Mojo::Util qw(encode);

our @EXPORT_OK = qw(csv_document csv_text_cell);

# CSV táblázatkezelőben dolgozó felhasználóknak: pontosvessző az elválasztó (a
# magyar Excel listaelválasztója), CRLF sorvég, UTF-8 BOM-mal, hogy az ékezetek
# helyesen jelenjenek meg.
#
# Formula injection (CWE-1236). A táblázatkezelők képletként futtatják a cellát,
# ha az = + - @ karakterrel kezdődik, akkor is, ha előtte tabulátor, CR, LF vagy
# szóköz áll, illetve a teljes szélességű ＝ ＋ － ＠ változatok esetén is.
# Védekezés, mindhárom egyszerre érvényes:
#   1. Az oszlopok típusosak. A 'number' oszlop csak egyszerű decimális számot
#      fogad el (a -12.50 rendben van), minden más programozási hiba (croak);
#      a 'text' oszlop tartalma mindig megbízhatatlannak számít.
#   2. Ha a szöveges cella első nem üres karaktere ilyen kiváltó karakter (vagy
#      vezérlőkarakterrel kezdődik), aposztróf kerül elé, így a táblázatkezelő
#      szövegként mutatja. Egyébként az eredeti szöveg változatlan marad.
#   3. Minden szöveges cella idézőjelek közé kerül, a belső idézőjelek
#      megduplázódnak, így az értékben lévő elválasztó, idézőjel vagy sortörés
#      nem tudja szétbontani a sor szerkezetét.
#
# columns: [{label => 'Termék', key => 'name', type => 'text'|'number'}]

my $TRIGGER = qr/^[\s\x00-\x1F\x7F]*[=+\-@\x{FF1D}\x{FF0B}\x{FF0D}\x{FF20}]|^[\x00-\x1F\x7F]/;
my $NUMBER  = qr/^-?\d+(?:\.\d+)?\z/;

sub csv_text_cell ($value) {
  $value //= '';
  $value = "$value";
  $value = "'$value" if $value =~ $TRIGGER;
  return '"' . ($value =~ s/"/""/gr) . '"';
}

sub _number_cell ($value, $label) {
  return '' unless defined $value && length $value;
  croak "CSV column '$label' expects a number, got '$value'" unless $value =~ $NUMBER;
  return $value;
}

# A kódolt bájtsorozatot adja vissza, ami változtatás nélkül elküldhető.
sub csv_document ($columns, $rows) {
  my @lines = join ';', map { csv_text_cell($_->{label}) } @$columns;
  for my $row (@$rows) {
    push @lines, join ';', map {
      ($_->{type} // 'text') eq 'number' ? _number_cell($row->{$_->{key}}, $_->{label}) : csv_text_cell($row->{$_->{key}})
    } @$columns;
  }
  return encode('UTF-8', "\x{FEFF}" . join('', map {"$_\r\n"} @lines));
}

1;
