package StockFlow::Repository::PartnerRepository;
use Mojo::Base -base, -signatures;

has 'db';

our %SORTABLE = (
  name          => 'lower(name)',
  city          => 'lower(city)',
  revenue       => 'revenue',
  order_count   => 'order_count',
  last_order_at => 'last_order_at',
  created_at    => 'created_at',
);

# Árbevételbe csak a teljesített rendelések számítanak; nyitott az, ami még
# nem teljesült és nem is lett törölve.
my $BASE = q{
  SELECT p.id, p.partner_type, p.name, p.tax_number, p.email, p.phone, p.contact_name,
         p.postal_code, p.city, p.address_line, p.country_code, p.notes, p.is_archived,
         p.created_at, p.updated_at,
         COALESCE(o.order_count, 0)::int      AS order_count,
         COALESCE(o.open_order_count, 0)::int AS open_order_count,
         COALESCE(o.revenue, 0)::numeric(14,2) AS revenue,
         o.last_order_at
    FROM partners p
    LEFT JOIN (SELECT customer_id,
                      count(*) AS order_count,
                      count(*) FILTER (WHERE status IN ('draft', 'confirmed', 'fulfilling')) AS open_order_count,
                      sum(total_amount) FILTER (WHERE status = 'fulfilled') AS revenue,
                      max(created_at) AS last_order_at
                 FROM sales_orders GROUP BY customer_id) o ON o.customer_id = p.id
};

# Szűrők (%f): q, type (customer|supplier), status, sort, order, limit, offset
sub search ($self, %f) {
  my (@where, @bind);
  if (length($f{q} // '')) {
    my $like = '%' . ($f{q} =~ s/([\\%_])/\\$1/gr) . '%';
    push @where, '(name ILIKE ? OR tax_number ILIKE ? OR city ILIKE ? OR contact_name ILIKE ? OR email ILIKE ?)';
    push @bind, ($like) x 5;
  }
  # A 'both' típusú partner a vevők és a szállítók között is megjelenik.
  if ($f{type}) { push @where, q{partner_type IN (?, 'both')}; push @bind, $f{type} }
  if (($f{status} // 'active') ne 'all') {
    push @where, 'is_archived = ?';
    push @bind, ($f{status} // 'active') eq 'archived' ? 1 : 0;
  }

  my $where = @where ? 'WHERE ' . join(' AND ', @where) : '';
  my $sort  = $SORTABLE{$f{sort} // 'name'} // 'lower(name)';
  my $dir   = ($f{order} // 'asc') eq 'desc' ? 'DESC' : 'ASC';

  my $rows = $self->db->select_all(
    "SELECT *, count(*) OVER () AS total_count FROM ($BASE) x $where
      ORDER BY $sort $dir NULLS LAST, id LIMIT ? OFFSET ?",
    @bind, $f{limit} // 20, $f{offset} // 0);
  my $total = @$rows ? $rows->[0]{total_count}
    : $self->db->select_value("SELECT count(*) FROM ($BASE) x $where", @bind);
  delete $_->{total_count} for @$rows;
  return ($rows, 0 + $total);
}

sub find ($self, $id) {
  return $self->db->select_one("$BASE WHERE p.id = ?", $id);
}

sub lock ($self, $id) {
  return $self->db->select_one('SELECT * FROM partners WHERE id = ? FOR UPDATE', $id);
}

sub recent_orders ($self, $id, $limit = 10) {
  return $self->db->select_all(q{
    SELECT o.id, o.order_number, o.status, o.total_amount, o.created_at, w.code AS warehouse_code
      FROM sales_orders o JOIN warehouses w ON w.id = o.warehouse_id
     WHERE o.customer_id = ?
     ORDER BY o.created_at DESC, o.id DESC LIMIT ?}, $id, $limit);
}

sub has_sales_orders ($self, $id) {
  return $self->db->select_value('SELECT EXISTS (SELECT 1 FROM sales_orders WHERE customer_id = ?)', $id) ? 1 : 0;
}

# A bevételezés a szállítóját reference_type = 'partner' hivatkozással tárolja.
sub has_history ($self, $id) {
  return $self->db->select_value(q{
    SELECT EXISTS (SELECT 1 FROM sales_orders WHERE customer_id = ?)
        OR EXISTS (SELECT 1 FROM stock_movements WHERE reference_type = 'partner' AND reference_id = ?)},
    $id, $id) ? 1 : 0;
}

my @WRITABLE = qw(partner_type name tax_number email phone contact_name postal_code city
  address_line country_code notes);

sub insert ($self, $p) {
  my @cols = grep { exists $p->{$_} } @WRITABLE;
  return $self->db->select_value(
    sprintf('INSERT INTO partners (%s) VALUES (%s) RETURNING id', join(', ', @cols), join(', ', ('?') x @cols)),
    @{$p}{@cols});
}

sub update ($self, $id, $changes) {
  my @cols = grep { exists $changes->{$_} } @WRITABLE;
  return unless @cols;
  $self->db->execute(sprintf('UPDATE partners SET %s WHERE id = ?', join(', ', map {"$_ = ?"} @cols)),
    @{$changes}{@cols}, $id);
}

sub set_archived ($self, $id, $archived) {
  $self->db->execute('UPDATE partners SET is_archived = ? WHERE id = ?', $archived ? 1 : 0, $id);
}

sub delete ($self, $id) {
  $self->db->execute('DELETE FROM partners WHERE id = ?', $id);
}

1;
