package StockFlow::Controller::Category;
use Mojo::Base 'Mojolicious::Controller', -signatures;

use StockFlow::Error;
use StockFlow::Validator qw(validate);

sub list ($c) {
  $c->render(json => {data => $c->repo->categories->list});
}

# Egyszerű törzsadat-felvétel, ezért nincs külön service: a validálás után a név
# egyedi indexének ütközését (SQLSTATE 23505) 409-es category_exists hibára fordítjuk.
sub create ($c) {
  my $data = validate($c->json_body, {
    name        => {type => 'string', required => 1, max => 100},
    description => {type => 'text', max => 500},
  });
  my $category = eval { $c->repo->categories->create(%$data) };
  unless ($category) {
    StockFlow::Error->conflict('category_exists', 'A category with this name already exists',
      {name => 'taken'})
      if ($c->db->sqlstate // '') eq '23505';
    die $@;
  }
  $c->audit(event_type => 'category.created', entity_type => 'category', entity_id => $category->{id},
    payload => {name => $category->{name}});
  $c->render(status => 201, json => {data => $category});
}

1;
