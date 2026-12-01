package StockFlow::Controller::Inventory;
use Mojo::Base 'Mojolicious::Controller', -signatures;

use StockFlow::Error;
use StockFlow::Repository::WarehouseRepository;
use StockFlow::Validator qw(validate);

sub warehouses ($c) {
  $c->render(json => {data => $c->repo->warehouses->list});
}

sub warehouse_stock ($c) {
  my $wh = $c->repo->warehouses->find($c->param('id')) or StockFlow::Error->not_found('Warehouse not found');
  my $q = validate($c->req->query_params->to_hash, {
    q             => {type => 'string', max => 100},
    in_stock_only => {type => 'bool', default => 0},
    sort          => {type => 'enum', values => [sort keys %StockFlow::Repository::WarehouseRepository::STOCK_SORTABLE],
                      default => 'sku'},
    order         => {type => 'enum', values => [qw(asc desc)], default => 'asc'},
    page          => {type => 'int', min => 1, max => 100_000, default => 1},
    per_page      => {type => 'int', min => 1, max => 200, default => 50},
  });
  my ($rows, $total) = $c->repo->warehouses->stock($wh->{id}, %$q, limit => $q->{per_page},
    offset => ($q->{page} - 1) * $q->{per_page});
  $c->render(json => {warehouse => $wh, data => $rows,
    meta => {page => $q->{page}, per_page => $q->{per_page}, total => $total}});
}

sub movements ($c) {
  my $q = validate($c->req->query_params->to_hash, {
    q            => {type => 'string', max => 100},
    product_id   => {type => 'id'},
    warehouse_id => {type => 'id'},
    type         => {type => 'enum', values => [sort keys %StockFlow::Repository::StockRepository::MOVEMENT_TYPES]},
    date_from    => {type => 'string', pattern => qr/^\d{4}-\d{2}-\d{2}$/},
    date_to      => {type => 'string', pattern => qr/^\d{4}-\d{2}-\d{2}$/},
    page         => {type => 'int', min => 1, max => 100_000, default => 1},
    per_page     => {type => 'int', min => 1, max => 200, default => 50},
  });
  my ($rows, $total) = $c->repo->stock->search_movements(%$q, limit => $q->{per_page},
    offset => ($q->{page} - 1) * $q->{per_page});
  $c->render(json => {data => $rows, meta => {page => $q->{page}, per_page => $q->{per_page}, total => $total}});
}

sub receive ($c) {
  $c->render(status => 201, json => {data => $c->service->inventory->receive($c->json_body, $c->actor)});
}

sub transfer ($c) {
  $c->render(status => 201, json => {data => $c->service->inventory->transfer($c->json_body, $c->actor)});
}

sub correct ($c) {
  $c->render(status => 201,
    json => {data => $c->service->inventory->correct($c->param('id'), $c->json_body, $c->actor)});
}

1;
