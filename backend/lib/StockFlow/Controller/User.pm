package StockFlow::Controller::User;
use Mojo::Base 'Mojolicious::Controller', -signatures;

use StockFlow::Repository::UserRepository;
use StockFlow::Validator qw(validate);

sub list ($c) {
  my $q = validate($c->req->query_params->to_hash, {
    q      => {type => 'string', max => 100},
    role   => {type => 'enum', values => [qw(admin staff viewer)]},
    status => {type => 'enum', values => [qw(active inactive all)], default => 'all'},
    sort   => {type => 'enum', values => [sort keys %StockFlow::Repository::UserRepository::SORTABLE],
               default => 'full_name'},
    order  => {type => 'enum', values => [qw(asc desc)], default => 'asc'},
  });
  $c->render(json => {data => $c->service->users->list(%$q)});
}

sub create ($c) {
  $c->render(status => 201, json => {data => $c->service->users->create($c->json_body, $c->actor)});
}

sub update ($c) {
  $c->render(json => {data => $c->service->users->update($c->param('id'), $c->json_body, $c->actor)});
}

sub reset_password ($c) {
  $c->service->users->reset_password($c->param('id'), $c->json_body, $c->actor);
  $c->rendered(204);
}

1;
