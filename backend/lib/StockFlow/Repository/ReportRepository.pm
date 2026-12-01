package StockFlow::Repository::ReportRepository;
use Mojo::Base -base, -signatures;

# Csak olvasó aggregálások a dashboardhoz és a riportok oldalhoz.
#
# Mindenhol érvényes definíciók:
# - árbevétel: a teljesített rendelések total_amount összege, a fulfilled_at
#   szerinti napra számítva;
# - a dátumok budapesti idő ($TZ) szerinti naptári napok, a tartomány zárt
#   (mindkét végpont beletartozik);
# - készletérték: fizikai készlet × beszerzési ár;
# - alacsony készlet: aktív termék, amelynek szabad készlete (összes raktár)
#   legfeljebb az újrarendelési szint (ugyanaz a szabály, mint a terméklista
#   stock_status szűrőjében).

has 'db';

our $TZ = 'Europe/Budapest';

sub today ($self) {
  return $self->db->select_value("SELECT (now() AT TIME ZONE '$TZ')::date::text");
}

# Árbevétel naponként (vagy havonta); a hiányzó napokat a generate_series
# nullával tölti ki, hogy a diagramon ne legyenek lyukak.
sub sales_series ($self, $from, $to, %f) {
  my $unit = $f{bucket} // 'day';
  my ($wh_sql, @wh) = $self->_warehouse(%f);
  return $self->db->select_all(qq{
    WITH buckets AS (
      SELECT generate_series(date_trunc('$unit', ?::date), ?::date, '1 $unit')::date AS bucket
    ), sales AS (
      SELECT date_trunc('$unit', (o.fulfilled_at AT TIME ZONE '$TZ'))::date AS bucket,
             sum(o.total_amount) AS revenue, count(*) AS orders
        FROM sales_orders o
       WHERE o.status = 'fulfilled'
         AND (o.fulfilled_at AT TIME ZONE '$TZ')::date BETWEEN ?::date AND ?::date $wh_sql
       GROUP BY 1
    )
    SELECT b.bucket::text AS date, COALESCE(s.revenue, 0)::numeric(14,2) AS revenue,
           COALESCE(s.orders, 0)::int AS orders
      FROM buckets b LEFT JOIN sales s USING (bucket)
     ORDER BY b.bucket}, $from, $to, $from, $to, @wh);
}

sub sales_totals ($self, $from, $to, %f) {
  my ($wh_sql, @wh) = $self->_warehouse(%f);
  return $self->db->select_one(qq{
    SELECT COALESCE(sum(o.total_amount), 0)::numeric(14,2) AS revenue,
           count(*)::int AS orders,
           COALESCE(round(sum(o.total_amount) / NULLIF(count(*), 0), 2), 0)::numeric(14,2) AS average_order,
           COALESCE(sum((SELECT sum(i.quantity) FROM sales_order_items i WHERE i.order_id = o.id)), 0)::int AS units
      FROM sales_orders o
     WHERE o.status = 'fulfilled'
       AND (o.fulfilled_at AT TIME ZONE '$TZ')::date BETWEEN ?::date AND ?::date $wh_sql},
    $from, $to, @wh);
}

sub top_products ($self, $from, $to, %f) {
  my ($wh_sql, @wh) = $self->_warehouse(%f);
  return $self->db->select_all(qq{
    SELECT p.id, p.sku, p.name, c.name AS category_name, sum(i.quantity)::int AS quantity,
           sum(i.line_total)::numeric(14,2) AS revenue
      FROM sales_order_items i
      JOIN sales_orders o ON o.id = i.order_id
      JOIN products p     ON p.id = i.product_id
      LEFT JOIN categories c ON c.id = p.category_id
     WHERE o.status = 'fulfilled'
       AND (o.fulfilled_at AT TIME ZONE '$TZ')::date BETWEEN ?::date AND ?::date $wh_sql
     GROUP BY p.id, c.name ORDER BY revenue DESC, p.sku LIMIT ?}, $from, $to, @wh, exists $f{limit} ? $f{limit} : 10);
}

sub top_customers ($self, $from, $to, %f) {
  my ($wh_sql, @wh) = $self->_warehouse(%f);
  return $self->db->select_all(qq{
    SELECT c.id, c.name, count(*)::int AS orders, sum(o.total_amount)::numeric(14,2) AS revenue
      FROM sales_orders o JOIN partners c ON c.id = o.customer_id
     WHERE o.status = 'fulfilled'
       AND (o.fulfilled_at AT TIME ZONE '$TZ')::date BETWEEN ?::date AND ?::date $wh_sql
     GROUP BY c.id ORDER BY revenue DESC, c.name LIMIT ?}, $from, $to, @wh, $f{limit} // 10);
}

sub sales_by_category ($self, $from, $to, %f) {
  my ($wh_sql, @wh) = $self->_warehouse(%f);
  return $self->db->select_all(qq{
    SELECT COALESCE(c.name, 'Kategória nélkül') AS name, sum(i.quantity)::int AS quantity,
           sum(i.line_total)::numeric(14,2) AS revenue
      FROM sales_order_items i
      JOIN sales_orders o ON o.id = i.order_id
      JOIN products p     ON p.id = i.product_id
      LEFT JOIN categories c ON c.id = p.category_id
     WHERE o.status = 'fulfilled'
       AND (o.fulfilled_at AT TIME ZONE '$TZ')::date BETWEEN ?::date AND ?::date $wh_sql
     GROUP BY 1 ORDER BY revenue DESC}, $from, $to, @wh);
}

sub _warehouse ($self, %f) {
  return $f{warehouse_id} ? ('AND o.warehouse_id = ?', $f{warehouse_id}) : ('');
}

sub product_counts ($self) {
  return $self->db->select_one(q{
    SELECT count(*) FILTER (WHERE NOT is_archived)::int AS active_products,
           count(*) FILTER (WHERE NOT is_archived
                              AND created_at >= date_trunc('month', now() AT TIME ZONE 'Europe/Budapest')
                                                AT TIME ZONE 'Europe/Budapest')::int AS new_this_month
      FROM products});
}

sub open_orders ($self) {
  return $self->db->select_one(q{
    SELECT count(*)::int AS count, COALESCE(sum(total_amount), 0)::numeric(14,2) AS value,
           count(*) FILTER (WHERE status = 'draft')::int      AS draft,
           count(*) FILTER (WHERE status = 'confirmed')::int  AS confirmed,
           count(*) FILTER (WHERE status = 'fulfilling')::int AS fulfilling
      FROM sales_orders WHERE status IN ('draft', 'confirmed', 'fulfilling')});
}

sub stock_by_warehouse ($self) {
  return $self->db->select_all(q{
    SELECT w.id, w.code, w.name,
           COALESCE(sum(b.quantity_on_hand), 0)::int  AS quantity_on_hand,
           COALESCE(sum(b.quantity_reserved), 0)::int AS quantity_reserved,
           COALESCE(sum(b.quantity_on_hand * p.purchase_price), 0)::numeric(14,2) AS stock_value
      FROM warehouses w
      LEFT JOIN stock_balances b ON b.warehouse_id = w.id
      LEFT JOIN products p ON p.id = b.product_id
     WHERE w.is_active
     GROUP BY w.id ORDER BY w.code});
}

# Összesítés az aktív raktárakra, NUMERIC típusban az adatbázisban összegezve.
sub stock_totals ($self) {
  return $self->db->select_one(q{
    SELECT COALESCE(sum(b.quantity_on_hand * p.purchase_price), 0)::numeric(14,2) AS stock_value,
           COALESCE(sum(b.quantity_on_hand), 0)::int  AS quantity_on_hand,
           COALESCE(sum(b.quantity_reserved), 0)::int AS quantity_reserved
      FROM stock_balances b
      JOIN warehouses w ON w.id = b.warehouse_id AND w.is_active
      JOIN products p   ON p.id = b.product_id});
}

sub stock_by_category ($self) {
  return $self->db->select_all(q{
    SELECT COALESCE(c.name, 'Kategória nélkül') AS name,
           COALESCE(sum(b.quantity_on_hand), 0)::int AS quantity_on_hand,
           COALESCE(sum(b.quantity_on_hand * p.purchase_price), 0)::numeric(14,2) AS stock_value
      FROM products p
      LEFT JOIN categories c ON c.id = p.category_id
      LEFT JOIN stock_balances b ON b.product_id = p.id
     WHERE NOT p.is_archived
     GROUP BY 1 HAVING COALESCE(sum(b.quantity_on_hand), 0) > 0
     ORDER BY stock_value DESC});
}

# A legsürgősebb elöl: előbb az elfogyott termékek, majd az, amelyik a legjobban
# az újrarendelési szint alatt van. Ha $limit undef, minden termék visszajön
# (PostgreSQL-ben a LIMIT NULL azt jelenti, hogy nincs korlát).
sub low_stock ($self, $limit = undef) {
  return $self->db->select_all(q{
    SELECT p.id, p.sku, p.name, p.unit, p.reorder_level,
           COALESCE(s.on_hand, 0)::int AS quantity_on_hand,
           COALESCE(s.reserved, 0)::int AS quantity_reserved,
           (COALESCE(s.on_hand, 0) - COALESCE(s.reserved, 0))::int AS quantity_available
      FROM products p
      LEFT JOIN (SELECT product_id, sum(quantity_on_hand) AS on_hand, sum(quantity_reserved) AS reserved
                   FROM stock_balances GROUP BY product_id) s ON s.product_id = p.id
     WHERE NOT p.is_archived
       AND COALESCE(s.on_hand, 0) - COALESCE(s.reserved, 0) <= p.reorder_level
     ORDER BY (COALESCE(s.on_hand, 0) - COALESCE(s.reserved, 0)) <= 0 DESC,
              (COALESCE(s.on_hand, 0) - COALESCE(s.reserved, 0)) - p.reorder_level, p.sku
     LIMIT ?}, $limit);
}

sub low_stock_count ($self) {
  return 0 + $self->db->select_value(q{
    SELECT count(*) FROM products p
      LEFT JOIN (SELECT product_id, sum(quantity_on_hand - quantity_reserved) AS free
                   FROM stock_balances GROUP BY product_id) s ON s.product_id = p.id
     WHERE NOT p.is_archived AND COALESCE(s.free, 0) <= p.reorder_level});
}

sub recent_orders ($self, $limit = 6) {
  return $self->db->select_all(q{
    SELECT o.id, o.order_number, o.status, o.total_amount, o.created_at,
           c.name AS customer_name, w.code AS warehouse_code
      FROM sales_orders o
      JOIN partners c   ON c.id = o.customer_id
      JOIN warehouses w ON w.id = o.warehouse_id
     ORDER BY o.created_at DESC, o.id DESC LIMIT ?}, $limit);
}

1;
