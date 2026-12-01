package StockFlow::Service::ProductService;
use Mojo::Base -base, -signatures;

use Mojo::JSON ();
use StockFlow::Error;
use StockFlow::Validator qw(validate);

# A termékkatalógus üzleti szabályai. A webes rétegtől független: minden metódus
# a kérés helyett egy $actor ({user_id, ip}) paramétert kap az audit naplóhoz.

has 'db';
has 'products';      # StockFlow::Repository::ProductRepository
has 'categories';    # StockFlow::Repository::CategoryRepository
has 'audit';         # StockFlow::Repository::AuditRepository

my %RULES = (
  sku            => {type => 'string', required => 1, uppercase => 1, max => 32,
                     pattern => qr/^[A-Z0-9][A-Z0-9-]{1,31}$/},
  name           => {type => 'string', required => 1, max => 200},
  description    => {type => 'text',   max => 2000},
  category_id    => {type => 'id'},
  unit           => {type => 'string', max => 10, default => 'db'},
  purchase_price => {type => 'money',  default => '0.00'},
  sale_price     => {type => 'money',  default => '0.00'},
  reorder_level  => {type => 'int',    min => 0, max => 1_000_000, default => 0},
);

sub search ($self, %query) {
  return $self->products->search(%query);
}

sub get ($self, $id) {
  my $product = $self->products->find($id) or StockFlow::Error->not_found('Product not found');
  $product->{stock}       = $self->products->stock_by_warehouse($id);
  $product->{has_history} = $self->products->has_history($id) ? Mojo::JSON::true : Mojo::JSON::false;
  return $product;
}

sub movements ($self, $id, $limit = 50) {
  $self->products->find($id) or StockFlow::Error->not_found('Product not found');
  return $self->products->movements($id, $limit);
}

sub create ($self, $input, $actor) {
  my $data = validate($input, \%RULES);
  $data->{unit} //= 'db';

  return $self->db->txn(sub {
    $self->_check_category($data->{category_id});
    my $id = $self->_unique_sku(sub { $self->products->insert($data) });
    $self->_audit($actor, 'product.created', $id, {sku => $data->{sku}});
    return $self->products->find($id);
  });
}

sub update ($self, $id, $input, $actor) {
  my $data = validate($input, \%RULES, partial => 1);
  $data->{unit} //= 'db' if exists $data->{unit};

  return $self->db->txn(sub {
    my $current = $self->products->lock($id) or StockFlow::Error->not_found('Product not found');
    StockFlow::Error->conflict('product_archived', 'Archived products cannot be edited; restore it first')
      if $current->{is_archived};

    my %changes = map { $_ => $data->{$_} } grep { _differs($current->{$_}, $data->{$_}) } keys %$data;
    return $self->products->find($id) unless %changes;

    if (exists $changes{sku} && $self->products->has_history($id)) {
      StockFlow::Error->conflict('sku_locked',
        'The SKU cannot change once stock movements or orders reference the product');
    }
    $self->_check_category($changes{category_id}) if exists $changes{category_id};

    $self->_unique_sku(sub { $self->products->update($id, \%changes) });
    $self->_audit($actor, 'product.updated', $id,
      {changes => {map { $_ => [$current->{$_}, $changes{$_}] } keys %changes}});
    return $self->products->find($id);
  });
}

sub archive ($self, $id, $actor) {
  return $self->db->txn(sub {
    my $current = $self->products->lock($id) or StockFlow::Error->not_found('Product not found');
    return $self->products->find($id) if $current->{is_archived};

    my $open = $self->products->open_order_numbers($id);
    StockFlow::Error->conflict('product_in_open_orders',
      'The product is on open orders; complete or cancel them before archiving', {orders => $open})
      if @$open;

    $self->products->set_archived($id, 1);
    $self->_audit($actor, 'product.archived', $id, {sku => $current->{sku}});
    return $self->products->find($id);
  });
}

sub unarchive ($self, $id, $actor) {
  return $self->db->txn(sub {
    my $current = $self->products->lock($id) or StockFlow::Error->not_found('Product not found');
    return $self->products->find($id) unless $current->{is_archived};
    $self->products->set_archived($id, 0);
    $self->_audit($actor, 'product.unarchived', $id, {sku => $current->{sku}});
    return $self->products->find($id);
  });
}

# Fizikai törlés csak olyan tévesen felvitt terméknél lehetséges, amelynek még
# nem volt készletmozgása vagy rendelése; egyébként archiválni kell.
sub delete ($self, $id, $actor) {
  $self->db->txn(sub {
    my $current = $self->products->lock($id) or StockFlow::Error->not_found('Product not found');
    StockFlow::Error->conflict('product_in_use',
      'The product has stock movements or orders; archive it instead of deleting')
      if $self->products->has_history($id);
    $self->products->delete($id);
    $self->_audit($actor, 'product.deleted', $id, {sku => $current->{sku}, name => $current->{name}});
  });
  return;
}

sub _check_category ($self, $category_id) {
  return unless defined $category_id;
  StockFlow::Error->validation({category_id => 'not_found'})
    unless $self->categories->find($category_id);
}

# Lefuttat egy írást, és az SKU egyedi indexének megsértését (SQLSTATE 23505)
# tiszta 409-es sku_taken hibává alakítja. Párhuzamos mentésnél ez a végső védelem.
sub _unique_sku ($self, $cb) {
  my @result;
  my $ok = eval { @result = $cb->(); 1 };
  return wantarray ? @result : $result[0] if $ok;
  my $err = $@;
  if (($self->db->sqlstate // '') eq '23505' && "$err" =~ /products_sku_uq/) {
    StockFlow::Error->conflict('sku_taken', 'Another product already uses this SKU',
      {sku => 'taken'});
  }
  die $err;
}

sub _differs ($old, $new) {
  return 0 if !defined $old && !defined $new;
  return 1 if !defined $old || !defined $new;
  return "$old" ne "$new";
}

sub _audit ($self, $actor, $event, $id, $payload) {
  $self->audit->record(user_id => $actor->{user_id}, ip_address => $actor->{ip},
    event_type => $event, entity_type => 'product', entity_id => $id, payload => $payload);
}

1;
