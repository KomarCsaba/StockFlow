package StockFlow::Controller::Report;
use Mojo::Base 'Mojolicious::Controller', -signatures;

use Mojo::Util qw(encode);

sub dashboard ($c) {
  $c->render(json => {data => $c->service->reports->dashboard($c->req->query_params->to_hash)});
}

sub sales ($c) {
  $c->render(json => {data => $c->service->reports->sales($c->req->query_params->to_hash)});
}

sub inventory ($c) {
  $c->render(json => {data => $c->service->reports->inventory});
}

sub sales_csv ($c) {
  my $r = $c->service->reports->sales_by_product($c->req->query_params->to_hash);
  $c->_csv("ertekesites_$r->{date_from}_$r->{date_to}.csv",
    ['Cikkszám', 'Termék', 'Kategória', 'Eladott mennyiség', 'Bevétel (Ft)'],
    [map { [@{$_}{qw(sku name category_name quantity revenue)}] } @{$r->{rows}}]);
}

sub low_stock_csv ($c) {
  my $rows = $c->service->reports->inventory->{low_stock};
  $c->_csv('alacsony_keszlet.csv',
    ['Cikkszám', 'Termék', 'Készlet', 'Foglalt', 'Szabad', 'Rendelési szint'],
    [map { [@{$_}{qw(sku name quantity_on_hand quantity_reserved quantity_available reorder_level)}] } @$rows]);
}

# Semicolon-separated UTF-8 with BOM: opens correctly in a Hungarian Excel.
# Cells starting with = + - @ are prefixed so they can't run as formulas.
sub _csv ($c, $filename, $header, $rows) {
  my $cell = sub ($v) {
    $v //= '';
    $v = "'$v" if $v =~ /^[=+\-@]/ && $v !~ /^-?\d+(?:\.\d+)?$/;
    return $v =~ /[";\r\n]/ ? '"' . ($v =~ s/"/""/gr) . '"' : $v;
  };
  my $body = join '', map { join(';', map { $cell->($_) } @$_) . "\r\n" } $header, @$rows;
  $c->res->headers->content_type('text/csv; charset=UTF-8');
  $c->res->headers->content_disposition(qq{attachment; filename="$filename"});
  $c->render(data => encode('UTF-8', "\x{FEFF}$body"));
}

1;
