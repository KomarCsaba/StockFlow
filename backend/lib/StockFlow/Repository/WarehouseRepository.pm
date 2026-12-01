package StockFlow::Repository::WarehouseRepository;
use Mojo::Base -base, -signatures;

has 'db';

sub list ($self) {
  return $self->db->select_all(q{
    SELECT w.id, w.code, w.name, w.city, w.is_active,
           count(b.product_id) FILTER (WHERE b.quantity_on_hand > 0)::int AS product_count,
           COALESCE(sum(b.quantity_on_hand), 0)::int                      AS quantity_on_hand,
           COALESCE(sum(b.quantity_reserved), 0)::int                     AS quantity_reserved,
           COALESCE(sum(b.quantity_on_hand * p.purchase_price), 0)::numeric(14,2) AS stock_value
      FROM warehouses w
      LEFT JOIN stock_balances b ON b.warehouse_id = w.id
      LEFT JOIN products p       ON p.id = b.product_id
     GROUP BY w.id
     ORDER BY w.id});
}

sub find ($self, $id) {
  return $self->db->select_one('SELECT id, code, name, city, is_active FROM warehouses WHERE id = ?', $id);
}

our %STOCK_SORTABLE = (
  sku                => 'p.sku',
  name               => 'lower(p.name)',
  quantity_on_hand   => 'quantity_on_hand',
  quantity_available => 'quantity_available',
);

# Minden aktív termék az adott raktárban lévő egyenlegével (nulla, ha nincs sora).
sub stock ($self, $warehouse_id, %f) {
  my @where = ('NOT p.is_archived');
  my @bind  = ($warehouse_id);
  if (length($f{q} // '')) {
    my $like = '%' . ($f{q} =~ s/([\\%_])/\\$1/gr) . '%';
    push @where, '(p.sku ILIKE ? OR p.name ILIKE ?)';
    push @bind, $like, $like;
  }
  push @where, 'COALESCE(b.quantity_on_hand, 0) > 0' if $f{in_stock_only};
  my $sort = $STOCK_SORTABLE{$f{sort} // 'sku'} // 'p.sku';
  my $dir  = ($f{order} // 'asc') eq 'desc' ? 'DESC' : 'ASC';

  my $from = 'FROM products p
       LEFT JOIN stock_balances b ON b.product_id = p.id AND b.warehouse_id = ?
      WHERE ' . join(' AND ', @where);
  my $rows = $self->db->select_all(
    'SELECT p.id AS product_id, p.sku, p.name, p.unit, p.reorder_level, p.purchase_price,
            COALESCE(b.quantity_on_hand, 0)  AS quantity_on_hand,
            COALESCE(b.quantity_reserved, 0) AS quantity_reserved,
            COALESCE(b.quantity_on_hand - b.quantity_reserved, 0) AS quantity_available,
            count(*) OVER () AS total_count
       ' . $from . "
      ORDER BY $sort $dir, p.id LIMIT ? OFFSET ?",
    @bind, $f{limit} // 50, $f{offset} // 0);
  # A count(*) OVER () csak a visszaadott sorokon létezik; az utolsó utáni
  # oldalhoz is kell a valós összesen érték, hogy a kliens vissza tudjon lapozni.
  my $total = @$rows ? $rows->[0]{total_count} : $self->db->select_value("SELECT count(*) $from", @bind);
  delete $_->{total_count} for @$rows;
  return ($rows, 0 + $total);
}

1;
