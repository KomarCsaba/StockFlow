package StockFlow::Controller::Order;
use Mojo::Base 'Mojolicious::Controller', -signatures;

use StockFlow::Repository::OrderRepository;
use StockFlow::Validator qw(validate);

sub list ($c) {
  my $q = validate($c->req->query_params->to_hash, {
    q            => {type => 'string', max => 100},
    status       => {type => 'enum', values => ['open', @StockFlow::Repository::OrderRepository::STATUSES]},
    customer_id  => {type => 'id'},
    warehouse_id => {type => 'id'},
    date_from    => {type => 'string', pattern => qr/^\d{4}-\d{2}-\d{2}$/},
    date_to      => {type => 'string', pattern => qr/^\d{4}-\d{2}-\d{2}$/},
    sort         => {type => 'enum', values => [sort keys %StockFlow::Repository::OrderRepository::SORTABLE],
                     default => 'created_at'},
    order        => {type => 'enum', values => [qw(asc desc)], default => 'desc'},
    page         => {type => 'int', min => 1, max => 100_000, default => 1},
    per_page     => {type => 'int', min => 1, max => 100, default => 20},
  });
  my ($rows, $total) = $c->service->orders->search(%$q, limit => $q->{per_page},
    offset => ($q->{page} - 1) * $q->{per_page});
  $c->render(json => {data => $rows, meta => {page => $q->{page}, per_page => $q->{per_page},
    total => $total, status_counts => $c->repo->orders->status_counts(%$q)}});
}

sub show ($c) {
  $c->render(json => {data => $c->service->orders->get($c->param('id'))});
}

sub create ($c) {
  $c->render(status => 201, json => {data => $c->service->orders->create($c->json_body, $c->actor)});
}

sub update ($c) {
  $c->render(json => {data => $c->service->orders->update($c->param('id'), $c->json_body, $c->actor)});
}

sub confirm ($c) { $c->_act('confirm') }
sub start   ($c) { $c->_act('start') }
sub fulfil  ($c) { $c->_act('fulfil') }

sub cancel ($c) {
  my $body = $c->req->body ? $c->json_body : {};
  $c->render(json => {data => $c->service->orders->cancel($c->param('id'), $body, $c->actor)});
}

sub remove ($c) {
  $c->service->orders->delete($c->param('id'), $c->actor);
  $c->rendered(204);
}

sub _act ($c, $action) {
  $c->render(json => {data => $c->service->orders->$action($c->param('id'), $c->actor)});
}

1;
