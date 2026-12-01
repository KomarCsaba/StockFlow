package StockFlow::Controller::Partner;
use Mojo::Base 'Mojolicious::Controller', -signatures;

use StockFlow::Repository::PartnerRepository;
use StockFlow::Validator qw(validate);

sub list ($c) {
  my $q = validate($c->req->query_params->to_hash, {
    q        => {type => 'string', max => 100},
    type     => {type => 'enum', values => [qw(customer supplier)]},
    status   => {type => 'enum', values => [qw(active archived all)], default => 'active'},
    sort     => {type => 'enum', values => [sort keys %StockFlow::Repository::PartnerRepository::SORTABLE],
                 default => 'name'},
    order    => {type => 'enum', values => [qw(asc desc)], default => 'asc'},
    page     => {type => 'int', min => 1, max => 100_000, default => 1},
    per_page => {type => 'int', min => 1, max => 100, default => 20},
  });
  my ($rows, $total) = $c->service->partners->search(%$q, limit => $q->{per_page},
    offset => ($q->{page} - 1) * $q->{per_page});
  $c->render(json => {data => $rows, meta => {page => $q->{page}, per_page => $q->{per_page}, total => $total}});
}

sub show ($c) {
  $c->render(json => {data => $c->service->partners->get($c->param('id'))});
}

sub create ($c) {
  my $partner = $c->service->partners->create($c->json_body, $c->actor);
  $c->res->headers->location("/api/v1/partners/$partner->{id}");
  $c->render(status => 201, json => {data => $partner});
}

sub update ($c) {
  $c->render(json => {data => $c->service->partners->update($c->param('id'), $c->json_body, $c->actor)});
}

sub archive ($c) {
  $c->render(json => {data => $c->service->partners->archive($c->param('id'), $c->actor)});
}

sub unarchive ($c) {
  $c->render(json => {data => $c->service->partners->unarchive($c->param('id'), $c->actor)});
}

sub remove ($c) {
  $c->service->partners->delete($c->param('id'), $c->actor);
  $c->rendered(204);
}

1;
