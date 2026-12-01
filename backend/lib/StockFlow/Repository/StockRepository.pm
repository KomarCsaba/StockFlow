package StockFlow::Repository::StockRepository;
use Mojo::Base -base, -signatures;

# A készletegyenlegek és a mozgásnapló SQL-je. A párhuzamosság kezelésének
# kulcsa a zároló segédfüggvény: minden mennyiségváltozás a lock_balances()
# hívással kezdődik, amely rögzített sorrendben vesz sorzárakat.

has 'db';

# Létrehozza a hiányzó (üres) egyenlegsorokat, majd mindet zárolja egy
# (product_id, warehouse_id) szerint rendezett SELECT ... FOR UPDATE-tel.
# Az INSERT ... ON CONFLICT DO NOTHING miatt párhuzamos tranzakciók sem hoznak létre
# duplikált sort. A rögzített zárolási sorrend miatt az ugyanazokat a sorokat
# érintő tranzakciók sorba állnak, ahelyett hogy deadlockba futnának.
# Visszatérési érték: { "product_id/warehouse_id" => sor }.
sub lock_balances ($self, @pairs) {
  return {} unless @pairs;
  my %seen;
  my @unique = sort { $a->[0] <=> $b->[0] || $a->[1] <=> $b->[1] }
    grep { !$seen{"$_->[0]/$_->[1]"}++ } @pairs;

  my $values = join ', ', ('(?::bigint, ?::bigint)') x @unique;
  my @bind   = map {@$_} @unique;
  $self->db->execute(
    "INSERT INTO stock_balances (product_id, warehouse_id) VALUES $values ON CONFLICT DO NOTHING", @bind);

  my $rows = $self->db->select_all(
    "SELECT product_id, warehouse_id, quantity_on_hand, quantity_reserved
       FROM stock_balances
      WHERE (product_id, warehouse_id) IN ($values)
      ORDER BY product_id, warehouse_id
        FOR UPDATE", @bind);
  return {map { ("$_->{product_id}/$_->{warehouse_id}" => $_) } @$rows};
}

sub change_on_hand ($self, $product_id, $warehouse_id, $delta) {
  $self->db->execute(
    'UPDATE stock_balances SET quantity_on_hand = quantity_on_hand + ?
      WHERE product_id = ? AND warehouse_id = ?', $delta, $product_id, $warehouse_id);
}

sub change_reserved ($self, $product_id, $warehouse_id, $delta) {
  $self->db->execute(
    'UPDATE stock_balances SET quantity_reserved = quantity_reserved + ?
      WHERE product_id = ? AND warehouse_id = ?', $delta, $product_id, $warehouse_id);
}

sub add_movement ($self, %m) {
  return $self->db->select_one(
    'INSERT INTO stock_movements (product_id, warehouse_id, movement_type, quantity, reason,
                                  reference_type, reference_id, transfer_group,
                                  corrects_movement_id, created_by)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?) RETURNING id, created_at',
    @m{qw(product_id warehouse_id movement_type quantity reason reference_type reference_id
          transfer_group corrects_movement_id created_by)});
}

sub new_transfer_group ($self) { $self->db->select_value('SELECT gen_random_uuid()') }

sub find_movement ($self, $id, %opt) {
  my $lock = $opt{for_update} ? 'FOR UPDATE' : '';
  return $self->db->select_one("SELECT * FROM stock_movements WHERE id = ? $lock", $id);
}

sub corrected_quantity ($self, $movement_id) {
  return 0 + $self->db->select_value(
    'SELECT COALESCE(sum(quantity), 0) FROM stock_movements WHERE corrects_movement_id = ?', $movement_id);
}

our %MOVEMENT_TYPES = map { $_ => 1 } qw(receipt issue transfer_out transfer_in correction);

# Mozgásnapló lekérdezése. Szűrők (%f): q, product_id, warehouse_id, type,
# date_from, date_to, limit, offset
sub search_movements ($self, %f) {
  my (@where, @bind);
  if (length($f{q} // '')) {
    my $like = '%' . ($f{q} =~ s/([\\%_])/\\$1/gr) . '%';
    push @where, '(p.sku ILIKE ? OR p.name ILIKE ? OR m.reason ILIKE ?)';
    push @bind, $like, $like, $like;
  }
  for my $col (qw(product_id warehouse_id)) {
    next unless $f{$col};
    push @where, "m.$col = ?";
    push @bind, $f{$col};
  }
  if ($f{type})      { push @where, 'm.movement_type = ?'; push @bind, $f{type} }
  if ($f{date_from}) { push @where, 'm.created_at >= ?::date'; push @bind, $f{date_from} }
  if ($f{date_to})   { push @where, q{m.created_at < ?::date + 1}; push @bind, $f{date_to} }
  my $where = @where ? 'WHERE ' . join(' AND ', @where) : '';

  my $rows = $self->db->select_all(
    "SELECT m.id, m.product_id, p.sku, p.name AS product_name, m.warehouse_id,
            w.code AS warehouse_code, w.name AS warehouse_name,
            m.movement_type, m.quantity, m.reason, m.reference_type, m.reference_id,
            m.transfer_group, m.corrects_movement_id, m.created_at,
            u.full_name AS created_by_name,
            CASE WHEN m.reference_type = 'partner'     THEN pa.name END AS partner_name,
            CASE WHEN m.reference_type = 'sales_order' THEN o.order_number END AS order_number,
            (SELECT COALESCE(sum(c.quantity), 0) FROM stock_movements c
              WHERE c.corrects_movement_id = m.id)::int AS corrected_quantity,
            count(*) OVER () AS total_count
       FROM stock_movements m
       JOIN products p   ON p.id = m.product_id
       JOIN warehouses w ON w.id = m.warehouse_id
       JOIN users u      ON u.id = m.created_by
       LEFT JOIN partners pa    ON m.reference_type = 'partner' AND pa.id = m.reference_id
       LEFT JOIN sales_orders o ON m.reference_type = 'sales_order' AND o.id = m.reference_id
       $where
      ORDER BY m.created_at DESC, m.id DESC
      LIMIT ? OFFSET ?",
    @bind, $f{limit} // 50, $f{offset} // 0);
  # A count(*) OVER () csak a visszaadott sorokon létezik; az utolsó utáni
  # oldalhoz is kell a valós összesen érték, hogy a kliens vissza tudjon lapozni.
  my $total = @$rows ? $rows->[0]{total_count} : $self->db->select_value(
    "SELECT count(*) FROM stock_movements m JOIN products p ON p.id = m.product_id $where", @bind);
  delete $_->{total_count} for @$rows;
  return ($rows, 0 + $total);
}

1;
