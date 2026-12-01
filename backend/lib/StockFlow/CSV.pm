package StockFlow::CSV;
use Mojo::Base -strict, -signatures;

use Carp qw(croak);
use Exporter qw(import);
use Mojo::Util qw(encode);

our @EXPORT_OK = qw(csv_document csv_text_cell);

# CSV for spreadsheet users: semicolon separated (the Hungarian Excel list
# separator), CRLF line ends, UTF-8 with BOM so accents survive.
#
# Formula injection (CWE-1236). Spreadsheets run a cell as a formula when it
# starts with = + - @, and also after leading tab / CR / LF / spaces, and
# with the full-width forms ＝ ＋ － ＠. Defences, all applied:
#   1. Columns are typed. A 'number' column only accepts a plain decimal
#      (-12.50 is fine) and anything else is a programming error; a 'text'
#      column is always treated as untrusted.
#   2. A text cell whose first non-blank character is a trigger (or which
#      starts with a control character) gets a leading apostrophe, so the
#      spreadsheet shows it as text. The original text is kept otherwise.
#   3. Every text cell is quoted, embedded quotes are doubled, so separators,
#      quotes and line breaks inside a value can't break the row structure.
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

# Returns the encoded bytes, ready to send.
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
