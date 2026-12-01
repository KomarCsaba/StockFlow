package StockFlow::Controller::Report;
use Mojo::Base 'Mojolicious::Controller', -signatures;

use StockFlow::CSV qw(csv_document);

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
  $c->_csv("ertekesites_$r->{date_from}_$r->{date_to}.csv", [
    {label => 'Cikkszám',          key => 'sku'},
    {label => 'Termék',            key => 'name'},
    {label => 'Kategória',         key => 'category_name'},
    {label => 'Eladott mennyiség', key => 'quantity', type => 'number'},
    {label => 'Bevétel (Ft)',      key => 'revenue',  type => 'number'},
  ], $r->{rows});
}

sub low_stock_csv ($c) {
  $c->_csv('alacsony_keszlet.csv', [
    {label => 'Cikkszám',        key => 'sku'},
    {label => 'Termék',          key => 'name'},
    {label => 'Készlet',         key => 'quantity_on_hand',   type => 'number'},
    {label => 'Foglalt',         key => 'quantity_reserved',  type => 'number'},
    {label => 'Szabad',          key => 'quantity_available', type => 'number'},
    {label => 'Rendelési szint', key => 'reorder_level',      type => 'number'},
  ], $c->service->reports->low_stock_all);
}

sub _csv ($c, $filename, $columns, $rows) {
  $c->res->headers->content_type('text/csv; charset=UTF-8');
  $c->res->headers->content_disposition(qq{attachment; filename="$filename"});
  $c->render(data => csv_document($columns, $rows));
}

1;
