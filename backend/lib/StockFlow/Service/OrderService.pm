package StockFlow::Service::OrderService;
use Mojo::Base -base, -signatures;

use StockFlow::Error;
use StockFlow::Validator qw(validate);

# Vevői rendelések életciklusa és annak készlethatásai.
#
#   draft ──confirm──▶ confirmed ──start──▶ fulfilling ──fulfil──▶ fulfilled
#     │                   │  └──────────────fulfil──────────────────▲
#     └──────cancel───────┴──────────cancel──────────▶ cancelled
#
# - draft:      a tételek szerkeszthetők; nincs készlethatás.
# - confirm:    lefoglalja a készletet a rendelés raktárában (nő a
#               quantity_reserved, tételenként egy aktív foglalás). Ha bármelyik
#               tételhez nincs elég szabad készlet, az egész művelet elutasul.
# - fulfil:     kiadja a lefoglalt mennyiséget: az on_hand és a reserved is
#               csökken, 'issue' mozgások jönnek létre, a foglalások lezárulnak.
# - cancel:     felszabadítja az aktív foglalásokat; semmi nem hagyja el a raktárt.
#
# Zárolási sorrend minden műveletnél azonos: először a rendelés sora, utána a
# stock_balances sorok (product_id, warehouse_id) szerint rendezve. Az azonos
# sorrend miatt nem alakulhat ki deadlock. Ugyanarra a rendelésre érkező két
# kérést a rendelészár sorosítja (így egy rendelés pontosan egyszer teljesül
# vagy törlődik); az ugyanazért a készletért versengő rendeléseket a
# készletsorok zárja sorosítja (így soha nincs túlfoglalás).

has 'db';
has 'orders';   # StockFlow::Repository::OrderRepository
has 'stock';    # StockFlow::Repository::StockRepository
has 'audit';

use constant {MAX_QTY => 100_000, MAX_LINES => 100};

# Állapotgép: művelet => azok az állapotok, amelyekből a művelet megengedett.
my %TRANSITIONS = (
  confirm => [qw(draft)],
  start   => [qw(confirmed)],
  fulfil  => [qw(confirmed fulfilling)],
  cancel  => [qw(draft confirmed fulfilling)],
  update  => [qw(draft)],
  delete  => [qw(draft)],
);

sub search ($self, %q) { $self->orders->search(%q) }

sub get ($self, $id) {
  my $order = $self->orders->find($id) or StockFlow::Error->not_found('Order not found');
  $order->{items}   = $self->orders->items($id);
  $order->{events}  = $self->orders->events($id);
  $order->{actions} = [grep { $self->_allowed($_, $order->{status}) } qw(update confirm start fulfil cancel delete)];
  return $order;
}

sub create ($self, $input, $actor) {
  my $data = validate($input, {
    customer_id  => {type => 'id', required => 1},
    warehouse_id => {type => 'id', required => 1},
    notes        => {type => 'text', max => 2000},
  });
  my $lines = $self->_lines($input->{lines});

  my $id = $self->db->txn(sub {
    $self->_customer($data->{customer_id});
    $self->_warehouse($data->{warehouse_id});
    my $products = $self->_products($lines);
    $_->{unit_price} //= $products->{$_->{product_id}}{sale_price} for @$lines;

    my $id = $self->orders->insert({%$data, order_number => $self->orders->next_number,
      created_by => $actor->{user_id}});
    $self->orders->replace_items($id, $lines);
    my $o = $self->orders->find($id);
    $self->_audit($actor, 'order.created', $id, {order_number => $o->{order_number},
      total_amount => $o->{total_amount}, lines => $self->_line_summary($lines, $products)});
    return $id;
  });
  return $self->get($id);
}

sub update ($self, $id, $input, $actor) {
  my $data = validate($input, {
    customer_id  => {type => 'id', required => 1},
    warehouse_id => {type => 'id', required => 1},
    notes        => {type => 'text', max => 2000},
  }, partial => 1, allow_empty => ref $input eq 'HASH' && exists $input->{lines});
  my $lines = exists $input->{lines} ? $self->_lines($input->{lines}) : undef;

  $self->db->txn(sub {
    my $order = $self->_lock($id, 'update');
    $self->_customer($data->{customer_id})   if exists $data->{customer_id};
    $self->_warehouse($data->{warehouse_id}) if exists $data->{warehouse_id};
    $self->orders->update($id, $data);

    my %payload = (changes => {map { $_ => {old => $order->{$_}, new => $data->{$_}} }
      grep { ($order->{$_} // '') ne ($data->{$_} // '') } keys %$data});
    if ($lines) {
      my $products = $self->_products($lines);
      $_->{unit_price} //= $products->{$_->{product_id}}{sale_price} for @$lines;
      $self->orders->replace_items($id, $lines);
      $payload{lines} = $self->_line_summary($lines, $products);
    }
    $self->_audit($actor, 'order.updated', $id, \%payload);
  });
  return $self->get($id);
}

# Minden tételre lefoglalja a készletet, mindent vagy semmit elven: előbb
# zárolva ellenőrzi az összes sort, és csak hiány nélkül ír bármit. Hiány esetén
# az insufficient_stock hiba tételesen visszaadja, miből mennyi hiányzik.
sub confirm ($self, $id, $actor) {
  $self->db->txn(sub {
    my $order = $self->_lock($id, 'confirm');
    $self->_customer($order->{customer_id});
    $self->_warehouse($order->{warehouse_id});
    my $items = $self->orders->raw_items($id);
    StockFlow::Error->conflict('order_empty', 'An order without lines cannot be confirmed') unless @$items;
    my $products = $self->_products($items, 'items');

    my $wid    = $order->{warehouse_id};
    my $locked = $self->stock->lock_balances(map { [$_->{product_id}, $wid] } @$items);
    my @short;
    for my $i (@$items) {
      my $b = $locked->{"$i->{product_id}/$wid"};
      my $free = $b->{quantity_on_hand} - $b->{quantity_reserved};
      push @short, {product_id => $i->{product_id}, sku => $products->{$i->{product_id}}{sku},
        requested => $i->{quantity}, available => $free} if $free < $i->{quantity};
    }
    StockFlow::Error->conflict('insufficient_stock',
      'Not enough free stock in the order\'s warehouse', {lines => \@short}) if @short;

    for my $i (@$items) {
      $self->stock->change_reserved($i->{product_id}, $wid, $i->{quantity});
      $self->orders->add_reservation(order_id => $id, order_item_id => $i->{id},
        product_id => $i->{product_id}, warehouse_id => $wid, quantity => $i->{quantity});
    }
    $self->orders->set_status($id, 'confirmed');
    $self->_audit($actor, 'order.confirmed', $id, {order_number => $order->{order_number},
      reserved => $self->_line_summary($items, $products)});
  });
  return $self->get($id);
}

# Megkezdődött a komissiózás; a foglalások változatlanok maradnak.
sub start ($self, $id, $actor) {
  $self->db->txn(sub {
    my $order = $self->_lock($id, 'start');
    $self->orders->set_status($id, 'fulfilling');
    $self->_audit($actor, 'order.fulfilling', $id, {order_number => $order->{order_number}});
  });
  return $self->get($id);
}

# Kiadja a lefoglalt mennyiséget. A rendelészár miatt rendelésenként legfeljebb
# egyszer fut le: a párhuzamos második kérés megvárja az elsőt, majd már
# teljesített állapotot lát, és invalid_transition hibát kap.
sub fulfil ($self, $id, $actor) {
  $self->db->txn(sub {
    my $order = $self->_lock($id, 'fulfil');
    my $reservations = $self->orders->active_reservations($id);
    StockFlow::Error->conflict('order_not_reserved', 'The order has no active reservations')
      unless @$reservations;

    $self->stock->lock_balances(map { [$_->{product_id}, $_->{warehouse_id}] } @$reservations);
    my @movements;
    for my $r (@$reservations) {
      $self->stock->change_reserved($r->{product_id}, $r->{warehouse_id}, -$r->{quantity});
      $self->stock->change_on_hand($r->{product_id}, $r->{warehouse_id}, -$r->{quantity});
      push @movements, $self->stock->add_movement(product_id => $r->{product_id},
        warehouse_id => $r->{warehouse_id}, movement_type => 'issue', quantity => -$r->{quantity},
        reason => "Rendelés teljesítése: $order->{order_number}", reference_type => 'sales_order',
        reference_id => $id, created_by => $actor->{user_id})->{id};
    }
    $self->orders->close_reservations($id, 'consumed');
    $self->orders->set_status($id, 'fulfilled');
    $self->_audit($actor, 'order.fulfilled', $id,
      {order_number => $order->{order_number}, movement_ids => \@movements});
  });
  return $self->get($id);
}

sub cancel ($self, $id, $input, $actor) {
  my $data = validate($input // {}, {reason => {type => 'string', max => 200}});
  $self->db->txn(sub {
    my $order = $self->_lock($id, 'cancel');
    my $reservations = $self->orders->active_reservations($id);
    if (@$reservations) {
      $self->stock->lock_balances(map { [$_->{product_id}, $_->{warehouse_id}] } @$reservations);
      $self->stock->change_reserved($_->{product_id}, $_->{warehouse_id}, -$_->{quantity}) for @$reservations;
      $self->orders->close_reservations($id, 'released');
    }
    $self->orders->set_status($id, 'cancelled');
    $self->_audit($actor, 'order.cancelled', $id, {order_number => $order->{order_number},
      previous_status => $order->{status}, reason => $data->{reason},
      released => [map { {product_id => $_->{product_id}, quantity => $_->{quantity}} } @$reservations]});
  });
  return $self->get($id);
}

# Csak piszkozat törölhető, mert az még soha nem érintette a készletet.
sub delete ($self, $id, $actor) {
  $self->db->txn(sub {
    my $order = $self->_lock($id, 'delete');
    $self->orders->delete($id);
    $self->_audit($actor, 'order.deleted', $id, {order_number => $order->{order_number}});
  });
  return;
}

sub _allowed ($self, $action, $status) { scalar grep { $_ eq $status } @{$TRANSITIONS{$action}} }

sub _lock ($self, $id, $action) {
  my $order = $self->orders->lock($id) or StockFlow::Error->not_found('Order not found');
  StockFlow::Error->conflict('invalid_transition', "Action '$action' is not allowed for a $order->{status} order",
    {status => $order->{status}, action => $action}) unless $self->_allowed($action, $order->{status});
  return $order;
}

# FOR SHARE: a vevő párhuzamos archiválása megvárja ezt a tranzakciót, így a
# saját „nincs nyitott rendelése” ellenőrzése már látja ezt a rendelést.
sub _customer ($self, $id) {
  my $c = $self->db->select_one(
    'SELECT id, partner_type, is_archived FROM partners WHERE id = ? FOR SHARE', $id);
  StockFlow::Error->validation({customer_id => 'not_found'}) unless $c;
  StockFlow::Error->validation({customer_id => 'archived'}) if $c->{is_archived};
  StockFlow::Error->validation({customer_id => 'not_customer'}) if $c->{partner_type} eq 'supplier';
  return $c;
}

sub _warehouse ($self, $id) {
  my $w = $self->db->select_one('SELECT id, is_active FROM warehouses WHERE id = ?', $id);
  StockFlow::Error->validation({warehouse_id => 'not_found'}) unless $w && $w->{is_active};
  return $w;
}

# A termékeket id szerint rendezve, FOR SHARE zárral olvassuk: így egy
# párhuzamos archiválás nem csúszhat be a rendelés mentése alá, a rendezett
# sorrend pedig a deadlockot előzi meg.
sub _products ($self, $lines, $field = 'lines') {
  my @ids  = map { $_->{product_id} } @$lines;
  my $rows = $self->db->select_all(
    'SELECT id, sku, sale_price, is_archived FROM products WHERE id IN (' . join(',', ('?') x @ids) . ')
      ORDER BY id FOR SHARE', @ids);
  my %by_id = map { $_->{id} => $_ } @$rows;
  my %errors;
  for my $i (0 .. $#$lines) {
    my $p = $by_id{$lines->[$i]{product_id}};
    $errors{"$field.$i.product_id"} = !$p ? 'not_found' : $p->{is_archived} ? 'archived' : next;
  }
  StockFlow::Error->validation(\%errors) if %errors;
  return \%by_id;
}

# Tételek validálása: [{product_id, quantity, unit_price?}], minden termék
# legfeljebb egyszer szerepelhet. A hibák tételindexszel (lines.N.mezo) jönnek
# vissza, hogy a frontend a megfelelő sorhoz tudja írni őket.
sub _lines ($self, $lines) {
  StockFlow::Error->validation({lines => 'required'}) unless ref $lines eq 'ARRAY' && @$lines;
  StockFlow::Error->validation({lines => 'too_many'}) if @$lines > MAX_LINES;

  my (%seen, %errors, @clean);
  for my $i (0 .. $#$lines) {
    if (ref $lines->[$i] ne 'HASH') { $errors{"lines.$i"} = 'invalid'; next }
    my $line = eval {
      validate($lines->[$i], {
        product_id => {type => 'id', required => 1},
        quantity   => {type => 'int', required => 1, min => 1, max => MAX_QTY},
        unit_price => {type => 'money'},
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

sub _line_summary ($self, $lines, $products) {
  return [map { {sku => $products->{$_->{product_id}}{sku}, quantity => $_->{quantity},
    defined $_->{unit_price} ? (unit_price => $_->{unit_price}) : ()} } @$lines];
}

sub _audit ($self, $actor, $event, $id, $payload) {
  $self->audit->record(user_id => $actor->{user_id}, ip_address => $actor->{ip},
    event_type => $event, entity_type => 'sales_order', entity_id => $id, payload => $payload);
}

1;
