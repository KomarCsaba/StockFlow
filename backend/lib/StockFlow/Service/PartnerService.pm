package StockFlow::Service::PartnerService;
use Mojo::Base -base, -signatures;

use Mojo::JSON ();
use StockFlow::Error;
use StockFlow::Validator qw(validate);

# Vevők és szállítók. Felépítése a ProductService-ével azonos: validálás,
# üzleti szabályok, sorzárolás és audit, a webes rétegtől függetlenül.

has 'db';
has 'partners';    # StockFlow::Repository::PartnerRepository
has 'audit';

my %RULES = (
  partner_type => {type => 'enum', required => 1, values => [qw(customer supplier both)]},
  name         => {type => 'string', required => 1, max => 200},
  tax_number   => {type => 'string', max => 20},
  email        => {type => 'email'},
  phone        => {type => 'string', max => 30, pattern => qr/^[0-9+()\/ -]{6,30}$/},
  contact_name => {type => 'string', max => 120},
  postal_code  => {type => 'string', max => 10},
  city         => {type => 'string', max => 100},
  address_line => {type => 'string', max => 200},
  country_code => {type => 'string', uppercase => 1, pattern => qr/^[A-Z]{2}$/, default => 'HU'},
  notes        => {type => 'text', max => 2000},
);

# Magyar adószám: 8 számjegy, ÁFA-kód (1–5), kétjegyű területi kód.
my $HU_TAX = qr/^\d{8}-[1-5]-\d{2}$/;

sub search ($self, %q) { $self->partners->search(%q) }

sub get ($self, $id) {
  my $p = $self->partners->find($id) or StockFlow::Error->not_found('Partner not found');
  $p->{recent_orders} = $self->partners->recent_orders($id);
  $p->{has_history}   = $self->partners->has_history($id) ? Mojo::JSON::true : Mojo::JSON::false;
  return $p;
}

sub create ($self, $input, $actor) {
  my $data = validate($input, \%RULES);
  $self->_check_tax_number($data->{tax_number}, $data->{country_code});

  return $self->db->txn(sub {
    my $id = $self->_unique(sub { $self->partners->insert($data) });
    $self->_audit($actor, 'partner.created', $id, {name => $data->{name}});
    return $self->partners->find($id);
  });
}

sub update ($self, $id, $input, $actor) {
  my $data = validate($input, \%RULES, partial => 1);

  return $self->db->txn(sub {
    my $current = $self->partners->lock($id) or StockFlow::Error->not_found('Partner not found');
    StockFlow::Error->conflict('partner_archived', 'Archived partners cannot be edited; restore it first')
      if $current->{is_archived};

    my %changes = map { $_ => $data->{$_} } grep { _differs($current->{$_}, $data->{$_}) } keys %$data;
    return $self->partners->find($id) unless %changes;

    if (($changes{partner_type} // '') eq 'supplier' && $self->partners->has_sales_orders($id)) {
      StockFlow::Error->conflict('partner_has_orders',
        'This partner has sales orders, so it must stay a customer (or both)', {partner_type => 'invalid'});
    }
    my $country = $changes{country_code} // $current->{country_code};
    $self->_check_tax_number($changes{tax_number} // $current->{tax_number}, $country)
      if exists $changes{tax_number} || exists $changes{country_code};

    $self->_unique(sub { $self->partners->update($id, \%changes) });
    $self->_audit($actor, 'partner.updated', $id,
      {changes => {map { $_ => [$current->{$_}, $changes{$_}] } keys %changes}});
    return $self->partners->find($id);
  });
}

sub archive ($self, $id, $actor) {
  return $self->db->txn(sub {
    my $current = $self->partners->lock($id) or StockFlow::Error->not_found('Partner not found');
    return $self->partners->find($id) if $current->{is_archived};

    my $open = $self->db->select_all(q{SELECT order_number FROM sales_orders
      WHERE customer_id = ? AND status IN ('draft', 'confirmed', 'fulfilling') ORDER BY 1}, $id);
    StockFlow::Error->conflict('partner_has_open_orders',
      'The partner has open orders; complete or cancel them before archiving',
      {orders => [map { $_->{order_number} } @$open]}) if @$open;

    $self->partners->set_archived($id, 1);
    $self->_audit($actor, 'partner.archived', $id, {name => $current->{name}});
    return $self->partners->find($id);
  });
}

sub unarchive ($self, $id, $actor) {
  return $self->db->txn(sub {
    my $current = $self->partners->lock($id) or StockFlow::Error->not_found('Partner not found');
    return $self->partners->find($id) unless $current->{is_archived};
    $self->partners->set_archived($id, 0);
    $self->_audit($actor, 'partner.unarchived', $id, {name => $current->{name}});
    return $self->partners->find($id);
  });
}

sub delete ($self, $id, $actor) {
  $self->db->txn(sub {
    my $current = $self->partners->lock($id) or StockFlow::Error->not_found('Partner not found');
    StockFlow::Error->conflict('partner_in_use',
      'The partner has orders or deliveries; archive it instead of deleting')
      if $self->partners->has_history($id);
    $self->partners->delete($id);
    $self->_audit($actor, 'partner.deleted', $id, {name => $current->{name}});
  });
  return;
}

sub _check_tax_number ($self, $tax, $country) {
  return unless defined $tax && ($country // 'HU') eq 'HU';
  StockFlow::Error->validation({tax_number => 'invalid'}) unless $tax =~ $HU_TAX;
}

sub _unique ($self, $cb) {
  my @r;
  return wantarray ? @r : $r[0] if eval { @r = $cb->(); 1 };
  my $err = $@;
  if (($self->db->sqlstate // '') eq '23505' && "$err" =~ /partners_tax_number_uq/) {
    StockFlow::Error->conflict('tax_number_taken', 'Another partner already has this tax number',
      {tax_number => 'taken'});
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
    event_type => $event, entity_type => 'partner', entity_id => $id, payload => $payload);
}

1;
