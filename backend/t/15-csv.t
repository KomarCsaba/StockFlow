# A CSV-író egységtesztje: formula injection elleni védelem, idézőjelezés,
# típusos számoszlopok, pontosvessző, CRLF és UTF-8 BOM.
use Test2::V0;
use Mojo::File qw(curfile);
use lib curfile->dirname->sibling('lib')->to_string;
use Mojo::Util qw(decode);
use StockFlow::CSV qw(csv_document csv_text_cell);

# Minden mód, ahogy egy cellából képlet lehet Excelben, LibreOffice-ban vagy Google Táblázatokban.
my @dangerous = (
  '=1+1', '+1+1', '-1+1', '@SUM(A1)', '=HYPERLINK("http://x","y")', q{=cmd|' /C calc'!A0},
  "\t=1+1", "\r=1+1", "\n=1+1", '  =1+1', "\x{3000}=1", "\x{FF1D}1+1", "\x{FF0B}1", "\x{FF0D}1", "\x{FF20}A1",
  "\x00text", "\x1Bformula",
);
for my $v (@dangerous) {
  my $cell = csv_text_cell($v);
  like $cell, qr/^"'/, 'neutralised: ' . ($v =~ s/([^\x20-\x7E])/sprintf('\\x{%X}', ord $1)/ger);
}

is csv_text_cell('Logitech MX Keys'), '"Logitech MX Keys"', 'plain text is only quoted';
is csv_text_cell('Árvíztűrő; "tükör"'), q{"Árvíztűrő; ""tükör"""}, 'separator and quotes stay inside the cell';
is csv_text_cell("két\r\nsor"), qq{"két\r\nsor"}, 'line breaks inside a value are quoted';
is csv_text_cell('-5'), q{"'-5"}, 'a text column never trusts a leading minus';
is csv_text_cell(undef), '""';

my $doc = decode('UTF-8', csv_document(
  [{label => 'Név', key => 'name'}, {label => 'Összeg', key => 'amount', type => 'number'}],
  [{name => '=1+1', amount => '-12.50'}, {name => 'Teszt', amount => undef}],
));
is $doc, qq{\x{FEFF}"Név";"Összeg"\r\n"'=1+1";-12.50\r\n"Teszt";\r\n}, 'typed columns: numbers stay numeric';

like dies { csv_document([{label => 'X', key => 'x', type => 'number'}], [{x => '=1+1'}]) },
  qr/expects a number/, 'a number column refuses anything that is not a number';

done_testing;
