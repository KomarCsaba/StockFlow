package StockFlow::Repository::OrderRepository;
use Mojo::Base -base, -signatures;

# A vevői rendelések, tételeik és a készletfoglalások SQL-je. Az állapotváltásokról
# és a készlethatásokról az OrderService dönt; ez a modul csak sorokat olvas és ír.

use Mojo::JSON qw(decode_json);

has 'db';

our @STATUSES = qw(draft confirmed fulfilling fulfilled cancelled);
our %OPEN     = map { $_ => 1 } qw(draft confirmed fulfilling);

our %SORTABLE = (
  order_number => 'o.id',
  customer     => 'lower(c.name)',
  total_amount => 'o.total_amount',
  status       => q{array_position(ARRAY['draft','confirmed','fulfilling','fulfilled','cancelled'], o.status)},
  created_at   => 'o.created_at',
);

my $BASE = q{
  SELECT o.id, o.order_number, o.status, o.customer_id, c.name AS customer_name,
         o.warehouse_id, w.code AS warehouse_code, w.name AS warehouse_name,
         o.notes, o.total_amount, o.created_by, u.full_name AS created_by_name,
         o.confirmed_at, o.fulfilled_at, o.cancelled_at, o.created_at, o.updated_at,
         (SELECT count(*) FROM sales_order_items i WHERE i.order_id = o.id)::int AS item_count
    FROM sales_orders o
    JOIN partners c   ON c.id = o.customer_id
    JOIN warehouses w ON w.id = o.warehouse_id
    JOIN users u      ON u.id = o.created_by
};

# Szűrők (%f): q, status, customer_id, warehouse_id, date_from, date_to, sort, order, limit, offset
sub search ($self, %f) {
  my ($where, @bind) = $self->_filters(%f);
  my $sort = $SORTABLE{$f{sort} // 'created_at'} // 'o.created_at';
  my $dir  = ($f{order} // 'desc') eq 'asc' ? 'ASC' : 'DESC';

  my $rows = $self->db->select_all(
    "SELECT * FROM ($BASE $where ORDER BY $sort $dir, o.id $dir LIMIT ? OFFSET ?) x",
    @bind, $f{limit} // 20, $f{offset} // 0);
  my $total = $self->db->select_value("SELECT count(*) FROM ($BASE $where) x", @bind);
  return ($rows, 0 + $total);
}

# Állapotonkénti darabszám ugyanazokkal a szűrőkkel, de magát az állapotszűrőt
# figyelmen kívül hagyva (a rendeléslista állapotfüleihez).
sub status_counts ($self, %f) {
  delete $f{status};
  my ($where, @bind) = $self->_filters(%f);
  my $rows = $self->db->select_all("SELECT status, count(*)::int AS n FROM ($BASE $where) x GROUP BY status", @bind);
  my %counts = map { $_ => 0 } @STATUSES;
  $counts{$_->{status}} = $_->{n} for @$rows;
  return \%counts;
}

sub _filters ($self, %f) {
  my (@where, @bind);
  if (length($f{q} // '')) {
    my $like = '%' . ($f{q} =~ s/([\\%_])/\\$1/gr) . '%';
    push @where, '(o.order_number ILIKE ? OR c.name ILIKE ?)';
    push @bind, $like, $like;
  }
  if ($f{status} && $f{status} eq 'open') {
    push @where, q{o.status IN ('draft', 'confirmed', 'fulfilling')};
  }
  elsif ($f{status}) { push @where, 'o.status = ?'; push @bind, $f{status} }
  for my $col (qw(customer_id warehouse_id)) {
    next unless $f{$col};
    push @where, "o.$col = ?";
    push @bind, $f{$col};
  }
  if ($f{date_from}) { push @where, 'o.created_at >= ?::date'; push @bind, $f{date_from} }
  if ($f{date_to})   { push @where, 'o.created_at < ?::date + 1'; push @bind, $f{date_to} }
  return ((@where ? 'WHERE ' . join(' AND ', @where) : ''), @bind);
}

sub find ($self, $id) {
  return $self->db->select_one("$BASE WHERE o.id = ?", $id);
}

# Sorzár magán a rendelésen (FOR UPDATE). Minden állapotváltás ezzel kezdődik,
# így az ugyanarra a rendelésre érkező két kérés sorban fut, és a második már
# azt az állapotot látja, amelyet az első hagyott maga után.
sub lock ($self, $id) {
  return $self->db->select_one('SELECT * FROM sales_orders WHERE id = ? FOR UPDATE', $id);
}

# A tételek a rendelés raktárának aktuális készletével és a tétel aktív
# foglalásával (ha van).
sub items ($self, $order_id) {
  return $self->db->select_all(q{
    SELECT i.id, i.product_id, p.sku, p.name AS product_name, p.unit, p.is_archived AS product_archived,
           i.quantity, i.unit_price, i.line_total,
           COALESCE(b.quantity_on_hand, 0)::int  AS quantity_on_hand,
           COALESCE(b.quantity_reserved, 0)::int AS quantity_reserved,
           r.quantity AS reserved_for_order
      FROM sales_order_items i
      JOIN sales_orders o ON o.id = i.order_id
      JOIN products p     ON p.id = i.product_id
      LEFT JOIN stock_balances b ON b.product_id = i.product_id AND b.warehouse_id = o.warehouse_id
      LEFT JOIN stock_reservations r ON r.order_item_id = i.id AND r.status = 'active'
     WHERE i.order_id = ?
     ORDER BY i.id}, $order_id);
}

sub next_number ($self) {
  return $self->db->select_value(
    q{SELECT 'ORD-' || to_char(now(), 'YYYY') || '-' || lpad(nextval('sales_order_number_seq')::text, 3, '0')});
}

sub insert ($self, $o) {
  return $self->db->select_value(
    'INSERT INTO sales_orders (order_number, customer_id, warehouse_id, notes, created_by)
     VALUES (?, ?, ?, ?, ?) RETURNING id',
    @{$o}{qw(order_number customer_id warehouse_id notes created_by)});
}

sub update ($self, $id, $changes) {
  my @cols = sort keys %$changes;
  return unless @cols;
  $self->db->execute(
    'UPDATE sales_orders SET ' . join(', ', map {"$_ = ?"} @cols) . ' WHERE id = ?',
    @{$changes}{@cols}, $id);
}

# A piszkozat tételeit egyben cseréljük: egyszerűbb, és a rendelészár alatt
# nincs versenyhelyzet. A végösszeget az adatbázis számolja NUMERIC típusban.
sub replace_items ($self, $order_id, $lines) {
  $self->db->execute('DELETE FROM sales_order_items WHERE order_id = ?', $order_id);
  for my $l (@$lines) {
    $self->db->execute(
      'INSERT INTO sales_order_items (order_id, product_id, quantity, unit_price) VALUES (?, ?, ?, ?)',
      $order_id, @{$l}{qw(product_id quantity unit_price)});
  }
  $self->db->execute(q{
    UPDATE sales_orders
       SET total_amount = (SELECT COALESCE(sum(line_total), 0) FROM sales_order_items WHERE order_id = ?)
     WHERE id = ?}, $order_id, $order_id);
}

# Új állapotba teszi a rendelést, és kitölti a hozzá tartozó időbélyeget.
sub set_status ($self, $id, $status) {
  my %stamp = (confirmed => 'confirmed_at', fulfilled => 'fulfilled_at', cancelled => 'cancelled_at');
  my $set = $stamp{$status} ? ", $stamp{$status} = now()" : '';
  $self->db->execute("UPDATE sales_orders SET status = ? $set WHERE id = ?", $status, $id);
}

sub raw_items ($self, $order_id) {
  return $self->db->select_all(
    'SELECT id, product_id, quantity, unit_price FROM sales_order_items WHERE order_id = ? ORDER BY id', $order_id);
}

sub add_reservation ($self, %r) {
  $self->db->execute(
    'INSERT INTO stock_reservations (order_id, order_item_id, product_id, warehouse_id, quantity)
     VALUES (?, ?, ?, ?, ?)', @r{qw(order_id order_item_id product_id warehouse_id quantity)});
}

sub active_reservations ($self, $order_id) {
  return $self->db->select_all(q{
    SELECT id, order_item_id, product_id, warehouse_id, quantity
      FROM stock_reservations WHERE order_id = ? AND status = 'active'
     ORDER BY product_id, warehouse_id FOR UPDATE}, $order_id);
}

sub close_reservations ($self, $order_id, $status) {
  $self->db->execute(q{
    UPDATE stock_reservations SET status = ?, closed_at = now()
     WHERE order_id = ? AND status = 'active'}, $status, $order_id);
}

sub delete ($self, $id) {
  $self->db->execute('DELETE FROM sales_orders WHERE id = ?', $id);
}

# A rendelés eseménytörténete a részletes nézethez, az audit naplóból.
sub events ($self, $order_id) {
  my $rows = $self->db->select_all(q{
    SELECT a.id, a.event_type, a.payload, a.created_at, u.full_name AS user_name
      FROM audit_events a LEFT JOIN users u ON u.id = a.user_id
     WHERE a.entity_type = 'sales_order' AND a.entity_id = ?
     ORDER BY a.created_at, a.id}, $order_id);
  $_->{payload} = decode_json($_->{payload}) for grep { !ref $_->{payload} } @$rows;
  return $rows;
}

1;
