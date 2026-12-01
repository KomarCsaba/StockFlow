package StockFlow::Controller::Product;
use Mojo::Base 'Mojolicious::Controller', -signatures;

use StockFlow::Repository::ProductRepository;
use StockFlow::Validator qw(validate);

sub list ($c) {
  my $q = validate($c->req->query_params->to_hash, {
    q            => {type => 'string', max => 100},
    category_id  => {type => 'id'},
    status       => {type => 'enum', values => [qw(active archived all)], default => 'active'},
    stock_status => {type => 'enum', values => [qw(in_stock low out_of_stock)]},
    sort         => {type => 'enum', values => [sort keys %StockFlow::Repository::ProductRepository::SORTABLE],
                     default => 'sku'},
    order        => {type => 'enum', values => [qw(asc desc)], default => 'asc'},
    page         => {type => 'int', min => 1, max => 100_000, default => 1},
    per_page     => {type => 'int', min => 1, max => 100, default => 20},
  });

  my ($rows, $total) = $c->service->products->search(
    %$q,
    limit  => $q->{per_page},
    offset => ($q->{page} - 1) * $q->{per_page},
  );
  $c->render(json => {
    data => $rows,
    meta => {page => $q->{page}, per_page => $q->{per_page}, total => $total},
  });
}

sub show ($c) {
  $c->render(json => {data => $c->service->products->get($c->param('id'))});
}

sub movements ($c) {
  my $q = validate($c->req->query_params->to_hash,
    {limit => {type => 'int', min => 1, max => 200, default => 50}});
  $c->render(json => {data => $c->service->products->movements($c->param('id'), $q->{limit})});
}

sub create ($c) {
  my $product = $c->service->products->create($c->json_body, $c->actor);
  $c->res->headers->location("/api/v1/products/$product->{id}");
  $c->render(status => 201, json => {data => $product});
}

sub update ($c) {
  $c->render(json => {data => $c->service->products->update($c->param('id'), $c->json_body, $c->actor)});
}

sub archive ($c) {
  $c->render(json => {data => $c->service->products->archive($c->param('id'), $c->actor)});
}

sub unarchive ($c) {
  $c->render(json => {data => $c->service->products->unarchive($c->param('id'), $c->actor)});
}

sub remove ($c) {
  $c->service->products->delete($c->param('id'), $c->actor);
  $c->rendered(204);
}

1;
