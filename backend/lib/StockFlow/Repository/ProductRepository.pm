package StockFlow::Repository::ProductRepository;
use Mojo::Base -base, -signatures;

has 'db';

# A kliens által választható rendezési oszlopok, biztonságos SQL-kifejezésekre
# leképezve. A rendezés az egyetlen hely, ahol felhasználói bemenet az SQL
# szövegébe kerülne, ezért csak ebből a fehérlistából választhat.
our %SORTABLE = (
  sku                => 'sku',
  name               => 'lower(name)',
  category           => 'lower(category_name)',
  sale_price         => 'sale_price',
  purchase_price     => 'purchase_price',
  quantity_available => 'quantity_available',
  created_at         => 'created_at',
);

my $BASE = q{
  SELECT p.id, p.sku, p.name, p.description, p.category_id, c.name AS category_name, p.unit,
         p.purchase_price, p.sale_price, p.reorder_level, p.is_archived, p.archived_at,
         p.created_at, p.updated_at,
         COALESCE(s.on_hand, 0)::int                          AS quantity_on_hand,
         COALESCE(s.reserved, 0)::int                         AS quantity_reserved,
         (COALESCE(s.on_hand, 0) - COALESCE(s.reserved, 0))::int AS quantity_available
    FROM products p
    LEFT JOIN categories c ON c.id = p.category_id
    LEFT JOIN (SELECT product_id, sum(quantity_on_hand) AS on_hand, sum(quantity_reserved) AS reserved
                 FROM stock_balances GROUP BY product_id) s ON s.product_id = p.id
};

my $WITH_STATUS = qq{
  SELECT *, CASE WHEN quantity_available <= 0             THEN 'out_of_stock'
                 WHEN quantity_available <= reorder_level THEN 'low'
                 ELSE 'in_stock' END AS stock_status
    FROM ($BASE) base
};

# Szűrők (%f): q, category_id, status (active|archived|all), stock_status,
#              sort, order, limit, offset
sub search ($self, %f) {
  my (@where, @bind);

  if (length($f{q} // '')) {
    my $like = '%' . ($f{q} =~ s/([\\%_])/\\$1/gr) . '%';
    push @where, '(sku ILIKE ? OR name ILIKE ?)';
    push @bind, $like, $like;
  }
  if ($f{category_id}) { push @where, 'category_id = ?'; push @bind, $f{category_id} }
  if (($f{status} // 'active') ne 'all') {
    push @where, 'is_archived = ?';
    push @bind, ($f{status} // 'active') eq 'archived' ? 1 : 0;
  }
  if ($f{stock_status}) { push @where, 'stock_status = ?'; push @bind, $f{stock_status} }

  my $where = @where ? 'WHERE ' . join(' AND ', @where) : '';
  my $sort  = $SORTABLE{$f{sort} // 'sku'} // 'sku';
  my $dir   = ($f{order} // 'asc') eq 'desc' ? 'DESC' : 'ASC';

  my $rows = $self->db->select_all(
    "SELECT *, count(*) OVER () AS total_count
       FROM ($WITH_STATUS) x
       $where
      ORDER BY $sort $dir NULLS LAST, id
      LIMIT ? OFFSET ?",
    @bind, $f{limit} // 20, $f{offset} // 0
  );

  my $total = @$rows ? $rows->[0]{total_count} : $self->_count_only($where, @bind);
  delete $_->{total_count} for @$rows;
  return ($rows, 0 + $total);
}

sub _count_only ($self, $where, @bind) {
  return $self->db->select_value("SELECT count(*) FROM ($WITH_STATUS) x $where", @bind);
}

sub find ($self, $id) {
  return $self->db->select_one("$WITH_STATUS WHERE id = ?", $id);
}

# Sorzár, amelyet minden írás használ, hogy a párhuzamos szerkesztések és
# archiválások sorban fussanak.
sub lock ($self, $id) {
  return $self->db->select_one('SELECT * FROM products WHERE id = ? FOR UPDATE', $id);
}

sub stock_by_warehouse ($self, $id) {
  return $self->db->select_all(q{
    SELECT w.id AS warehouse_id, w.code AS warehouse_code, w.name AS warehouse_name,
           COALESCE(b.quantity_on_hand, 0)  AS quantity_on_hand,
           COALESCE(b.quantity_reserved, 0) AS quantity_reserved,
           COALESCE(b.quantity_on_hand - b.quantity_reserved, 0) AS quantity_available
      FROM warehouses w
      LEFT JOIN stock_balances b ON b.warehouse_id = w.id AND b.product_id = ?
     WHERE w.is_active
     ORDER BY w.id}, $id);
}

sub movements ($self, $id, $limit = 50) {
  return $self->db->select_all(q{
    SELECT m.id, m.movement_type, m.quantity, m.reason, m.reference_type, m.reference_id,
           m.corrects_movement_id, m.created_at,
           w.code AS warehouse_code, w.name AS warehouse_name,
           u.full_name AS created_by_name,
           o.order_number
      FROM stock_movements m
      JOIN warehouses w ON w.id = m.warehouse_id
      JOIN users u      ON u.id = m.created_by
      LEFT JOIN sales_orders o ON m.reference_type = 'sales_order' AND o.id = m.reference_id
     WHERE m.product_id = ?
     ORDER BY m.created_at DESC, m.id DESC
     LIMIT ?}, $id, $limit);
}

# Igaz, ha bármely készletmozgás vagy rendeléstétel hivatkozik a termékre.
# Ettől kezdve csak archiválható, fizikailag nem törölhető.
sub has_history ($self, $id) {
  return $self->db->select_value(q{
    SELECT EXISTS (SELECT 1 FROM stock_movements   WHERE product_id = ?)
        OR EXISTS (SELECT 1 FROM sales_order_items WHERE product_id = ?)}, $id, $id) ? 1 : 0;
}

sub open_order_numbers ($self, $id) {
  my $rows = $self->db->select_all(q{
    SELECT DISTINCT o.order_number
      FROM sales_order_items i
      JOIN sales_orders o ON o.id = i.order_id
     WHERE i.product_id = ? AND o.status IN ('draft', 'confirmed', 'fulfilling')
     ORDER BY 1}, $id);
  return [map { $_->{order_number} } @$rows];
}

my @WRITABLE = qw(sku name description category_id unit purchase_price sale_price reorder_level);

sub insert ($self, $p) {
  my @cols = grep { exists $p->{$_} } @WRITABLE;
  my $id = $self->db->select_value(
    sprintf('INSERT INTO products (%s) VALUES (%s) RETURNING id',
      join(', ', @cols), join(', ', ('?') x @cols)),
    @{$p}{@cols});
  return $id;
}

sub update ($self, $id, $changes) {
  my @cols = grep { exists $changes->{$_} } @WRITABLE;
  return unless @cols;
  $self->db->execute(
    sprintf('UPDATE products SET %s WHERE id = ?', join(', ', map {"$_ = ?"} @cols)),
    @{$changes}{@cols}, $id);
}

sub set_archived ($self, $id, $archived) {
  $self->db->execute(
    'UPDATE products SET is_archived = ?, archived_at = CASE WHEN ? THEN now() END WHERE id = ?',
    $archived ? 1 : 0, $archived ? 1 : 0, $id);
}

sub delete ($self, $id) {
  $self->db->execute('DELETE FROM products WHERE id = ?', $id);
}

1;
