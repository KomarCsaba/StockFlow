package StockFlow::Service::InventoryService;
use Mojo::Base -base, -signatures;

use StockFlow::Error;
use StockFlow::Validator qw(validate);

# Fizikai készletműveletek: bevételezés, raktárak közötti átvezetés és
# korrekció. Minden művelet egyetlen tranzakció, amely
#   1. validálja a bemenetet és a hivatkozott törzsadatokat,
#   2. zárolja az érintett stock_balances sorokat (rögzített sorrend, FOR UPDATE),
#   3. a *zárolt* értékekből ellenőrzi a rendelkezésre álló készletet,
#   4. módosítja az egyenlegeket, és új sort fűz a módosíthatatlan mozgásnaplóhoz,
#   5. audit eseményt ír.
# Bármilyen hiba esetén minden visszagörgetődik: nincs félbemaradt bevételezés
# vagy átvezetés.

has 'db';
has 'stock';        # StockFlow::Repository::StockRepository
has 'warehouses';   # StockFlow::Repository::WarehouseRepository
has 'audit';

use constant MAX_QTY => 1_000_000;

sub receive ($self, $input, $actor) {
  my $data = validate($input, {
    warehouse_id => {type => 'id', required => 1},
    supplier_id  => {type => 'id'},
    reference    => {type => 'string', max => 60},
    reason       => {type => 'string', max => 200},
  });
  my $lines = $self->_lines($input->{lines});

  return $self->db->txn(sub {
    my $wh = $self->_active_warehouse($data->{warehouse_id}, 'warehouse_id');
    my $supplier;
    if ($data->{supplier_id}) {
      $supplier = $self->db->select_one(
        q{SELECT id, name FROM partners WHERE id = ? AND partner_type IN ('supplier', 'both') AND NOT is_archived},
        $data->{supplier_id}) or StockFlow::Error->validation({supplier_id => 'not_found'});
    }
    my $products = $self->_active_products($lines);

    my $reason = $data->{reason}
      // join(' ', 'Bevételezés', ($data->{reference} ? "(szállítólevél: $data->{reference})" : ()));
    $self->stock->lock_balances(map { [$_->{product_id}, $wh->{id}] } @$lines);

    my @movements;
    for my $line (@$lines) {
      $self->stock->change_on_hand($line->{product_id}, $wh->{id}, $line->{quantity});
      push @movements, $self->stock->add_movement(
        product_id => $line->{product_id}, warehouse_id => $wh->{id}, movement_type => 'receipt',
        quantity => $line->{quantity}, reason => $reason, created_by => $actor->{user_id},
        $supplier ? (reference_type => 'partner', reference_id => $supplier->{id}) : ())->{id};
    }

    $self->_audit($actor, 'stock.received', 'warehouse', $wh->{id}, {
      supplier_id => $data->{supplier_id}, reference => $data->{reference}, movement_ids => \@movements,
      lines => [map { {sku => $products->{$_->{product_id}}{sku}, quantity => $_->{quantity}} } @$lines],
    });
    return {movement_ids => \@movements, warehouse_id => $wh->{id}, lines => scalar @$lines};
  });
}

sub transfer ($self, $input, $actor) {
  my $data = validate($input, {
    from_warehouse_id => {type => 'id', required => 1},
    to_warehouse_id   => {type => 'id', required => 1},
    reason            => {type => 'string', max => 200},
  });
  StockFlow::Error->validation({to_warehouse_id => 'same_as_source'})
    if $data->{from_warehouse_id} == $data->{to_warehouse_id};
  my $lines = $self->_lines($input->{lines});

  return $self->db->txn(sub {
    my $from = $self->_active_warehouse($data->{from_warehouse_id}, 'from_warehouse_id');
    my $to   = $self->_active_warehouse($data->{to_warehouse_id},   'to_warehouse_id');
    my $products = $self->_active_products($lines);

    my $locked = $self->stock->lock_balances(map { ([$_->{product_id}, $from->{id}], [$_->{product_id}, $to->{id}]) } @$lines);

    # Csak a szabad készlet mozdulhat: a lefoglalt mennyiség már visszaigazolt
    # rendelésekhez tartozik.
    my @short;
    for my $line (@$lines) {
      my $b = $locked->{"$line->{product_id}/$from->{id}"};
      my $free = $b->{quantity_on_hand} - $b->{quantity_reserved};
      push @short, {product_id => $line->{product_id}, sku => $products->{$line->{product_id}}{sku},
        requested => $line->{quantity}, available => $free} if $free < $line->{quantity};
    }
    StockFlow::Error->conflict('insufficient_stock',
      'Not enough free stock in the source warehouse', {lines => \@short}) if @short;

    my $group  = $self->stock->new_transfer_group;
    my $reason = $data->{reason} // "Áthelyezés: $from->{code} → $to->{code}";
    for my $line (@$lines) {
      my ($pid, $qty) = @{$line}{qw(product_id quantity)};
      $self->stock->change_on_hand($pid, $from->{id}, -$qty);
      $self->stock->change_on_hand($pid, $to->{id},    $qty);
      $self->stock->add_movement(product_id => $pid, warehouse_id => $from->{id}, movement_type => 'transfer_out',
        quantity => -$qty, reason => $reason, transfer_group => $group, created_by => $actor->{user_id});
      $self->stock->add_movement(product_id => $pid, warehouse_id => $to->{id}, movement_type => 'transfer_in',
        quantity => $qty, reason => $reason, transfer_group => $group, created_by => $actor->{user_id});
    }

    $self->_audit($actor, 'stock.transferred', 'warehouse', $from->{id}, {
      to_warehouse_id => $to->{id}, transfer_group => $group,
      lines => [map { {sku => $products->{$_->{product_id}}{sku}, quantity => $_->{quantity}} } @$lines],
    });
    return {transfer_group => $group, lines => scalar @$lines};
  });
}

# A mozgásnapló sorait soha nem módosítjuk. A hibás bevételezést külön
# korrekciós mozgás javítja, amely az eredetire hivatkozik, és annak
# mennyiségét részben vagy egészben visszaveszi.
sub correct ($self, $movement_id, $input, $actor) {
  my $data = validate($input, {
    quantity => {type => 'int', required => 1, min => 1, max => MAX_QTY},
    reason   => {type => 'string', required => 1, max => 200},
  });

  return $self->db->txn(sub {
    my $m = $self->stock->find_movement($movement_id, for_update => 1)
      or StockFlow::Error->not_found('Stock movement not found');
    StockFlow::Error->conflict('not_correctable',
      'Only receipts can be corrected; orders and transfers are reversed through their own flows')
      unless $m->{movement_type} eq 'receipt';

    my $remaining = $m->{quantity} + $self->stock->corrected_quantity($m->{id});
    StockFlow::Error->conflict('correction_exceeds_receipt',
      'The correction is larger than what is left of the receipt', {remaining => $remaining})
      if $data->{quantity} > $remaining;

    my $b = $self->stock->lock_balances([$m->{product_id}, $m->{warehouse_id}])
      ->{"$m->{product_id}/$m->{warehouse_id}"};
    my $free = $b->{quantity_on_hand} - $b->{quantity_reserved};
    StockFlow::Error->conflict('insufficient_stock',
      'The units are no longer in stock (issued, transferred or reserved)', {available => $free})
      if $free < $data->{quantity};

    $self->stock->change_on_hand($m->{product_id}, $m->{warehouse_id}, -$data->{quantity});
    my $c = $self->stock->add_movement(product_id => $m->{product_id}, warehouse_id => $m->{warehouse_id},
      movement_type => 'correction', quantity => -$data->{quantity}, reason => $data->{reason},
      corrects_movement_id => $m->{id}, created_by => $actor->{user_id});

    $self->_audit($actor, 'stock.corrected', 'stock_movement', $m->{id},
      {correction_id => $c->{id}, quantity => -$data->{quantity}, reason => $data->{reason}});
    return {movement_id => $c->{id}, remaining => $remaining - $data->{quantity}};
  });
}

# A "lines" tömb validálása: [{product_id, quantity}], minden termék egyszer.
sub _lines ($self, $lines) {
  StockFlow::Error->validation({lines => 'required'}) unless ref $lines eq 'ARRAY' && @$lines;
  StockFlow::Error->validation({lines => 'too_many'}) if @$lines > 100;

  my (%seen, %errors, @clean);
  for my $i (0 .. $#$lines) {
    if (ref $lines->[$i] ne 'HASH') { $errors{"lines.$i"} = 'invalid'; next }
    my $line = eval {
      validate($lines->[$i], {
        product_id => {type => 'id', required => 1},
        quantity   => {type => 'int', required => 1, min => 1, max => MAX_QTY},
      });
    };
    if (!$line) {
      my $e = $@;
      die $e unless ref $e && $e->isa('StockFlow::Error');
      $errors{"lines.$i.$_"} = $e->details->{$_} for keys %{$e->details // {}};
      next;
    }
    if ($seen{$line->{product_id}}++) { $errors{"lines.$i.product_id"} = 'duplicate'; next }
    push @clean, $line;
  }
  StockFlow::Error->validation(\%errors) if %errors;
  return \@clean;
}

sub _active_warehouse ($self, $id, $field) {
  my $wh = $self->warehouses->find($id);
  StockFlow::Error->validation({$field => 'not_found'}) unless $wh && $wh->{is_active};
  return $wh;
}

sub _active_products ($self, $lines) {
  my @ids  = map { $_->{product_id} } @$lines;
  my $rows = $self->db->select_all(
    'SELECT id, sku, is_archived FROM products WHERE id IN (' . join(',', ('?') x @ids) . ')', @ids);
  my %by_id = map { $_->{id} => $_ } @$rows;
  my %errors;
  for my $i (0 .. $#$lines) {
    my $p = $by_id{$lines->[$i]{product_id}};
    $errors{"lines.$i.product_id"} = !$p ? 'not_found' : $p->{is_archived} ? 'archived' : next;
  }
  StockFlow::Error->validation(\%errors) if %errors;
  return \%by_id;
}

sub _audit ($self, $actor, $event, $type, $id, $payload) {
  $self->audit->record(user_id => $actor->{user_id}, ip_address => $actor->{ip},
    event_type => $event, entity_type => $type, entity_id => $id, payload => $payload);
}

1;
