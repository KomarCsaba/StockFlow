package StockFlow::Service::ReportService;
use Mojo::Base -base, -signatures;

use Time::Piece;
use Time::Seconds qw(ONE_DAY);

use StockFlow::Error;
use StockFlow::Validator qw(validate);

# Dashboard and report figures. The SQL aggregates live in ReportRepository;
# this layer decides the periods, the comparison with the previous period
# and the derived numbers (average order value, change in percent), so the
# frontend only formats what it receives.

has 'reports';   # StockFlow::Repository::ReportRepository

use constant MAX_RANGE_DAYS => 366;

sub dashboard ($self, $input) {
  my $q = validate($input, {days => {type => 'enum', values => [qw(7 30 90)], default => '30'}});
  my $to   = $self->reports->today;
  my $from = _shift($to, -($q->{days} - 1));
  my ($prev_from, $prev_to) = (_shift($from, -$q->{days}), _shift($from, -1));

  my $sales = $self->reports->sales_totals($from, $to);
  my $prev  = $self->reports->sales_totals($prev_from, $prev_to);
  my $stock = $self->reports->stock_by_warehouse;
  my $value = 0;
  $value += $_->{stock_value} for @$stock;

  return {
    period => {days => 0 + $q->{days}, date_from => $from, date_to => $to},
    kpis   => {
      %{$self->reports->product_counts},
      stock_value     => sprintf('%.2f', $value),
      open_orders     => $self->reports->open_orders,
      low_stock_count => $self->reports->low_stock_count,
      revenue         => $sales->{revenue},
      revenue_change  => _change($sales->{revenue}, $prev->{revenue}),
      fulfilled_orders => $sales->{orders},
    },
    sales         => $self->reports->sales_series($from, $to),
    recent_orders => $self->reports->recent_orders(6),
    low_stock     => $self->reports->low_stock(6),
  };
}

sub sales ($self, $input) {
  my ($from, $to, $days, %f) = $self->_period($input);
  my ($prev_from, $prev_to) = (_shift($from, -$days), _shift($from, -1));

  my $totals = $self->reports->sales_totals($from, $to, %f);
  my $prev   = $self->reports->sales_totals($prev_from, $prev_to, %f);
  $_->{average_order} = $_->{orders} ? sprintf('%.2f', $_->{revenue} / $_->{orders}) : '0.00' for $totals, $prev;

  # Daily bars stay readable up to about three months; beyond that, monthly.
  my $bucket = $days > 92 ? 'month' : 'day';
  return {
    period   => {date_from => $from, date_to => $to, days => $days, bucket => $bucket,
                 previous => {date_from => $prev_from, date_to => $prev_to}},
    totals   => $totals,
    previous => $prev,
    change   => {map { $_ => _change($totals->{$_}, $prev->{$_}) } qw(revenue orders units average_order)},
    series        => $self->reports->sales_series($from, $to, %f, bucket => $bucket),
    top_products  => $self->reports->top_products($from, $to, %f),
    top_customers => $self->reports->top_customers($from, $to, %f),
    by_category   => $self->reports->sales_by_category($from, $to, %f),
  };
}

# Every product sold in the period, for the CSV export.
sub sales_by_product ($self, $input) {
  my ($from, $to, $days, %f) = $self->_period($input);
  return {date_from => $from, date_to => $to,
    rows => $self->reports->top_products($from, $to, %f, limit => undef)};
}

# Either an explicit date_from/date_to range or "the last N days" (default 90).
sub _period ($self, $input) {
  my $today = $self->reports->today;
  my $last = validate({days => $input->{days}}, {days => {type => 'int', min => 1, max => MAX_RANGE_DAYS, default => 90}});
  my $q = validate($input, {
    date_from    => {type => 'string', pattern => qr/^\d{4}-\d{2}-\d{2}$/, default => _shift($today, 1 - $last->{days})},
    date_to      => {type => 'string', pattern => qr/^\d{4}-\d{2}-\d{2}$/, default => $today},
    warehouse_id => {type => 'id'},
  });
  my ($from, $to) = map { _date($q->{$_}, $_) } qw(date_from date_to);
  StockFlow::Error->validation({date_to => 'before_start'}) if $to < $from;
  my $days = int(($to - $from) / ONE_DAY) + 1;
  StockFlow::Error->validation({date_from => 'range_too_long'}) if $days > MAX_RANGE_DAYS;

  ($from, $to) = map { $_->ymd } $from, $to;
  return ($from, $to, $days, warehouse_id => $q->{warehouse_id});
}

sub inventory ($self) {
  my $wh = $self->reports->stock_by_warehouse;
  my ($value, $on_hand, $reserved) = (0, 0, 0);
  for (@$wh) { $value += $_->{stock_value}; $on_hand += $_->{quantity_on_hand}; $reserved += $_->{quantity_reserved} }
  return {
    totals       => {stock_value => sprintf('%.2f', $value), quantity_on_hand => $on_hand, quantity_reserved => $reserved},
    by_warehouse => $wh,
    by_category  => $self->reports->stock_by_category,
    low_stock    => $self->reports->low_stock(100),
  };
}

# Percent change rounded to one decimal; undef when there is no base.
sub _change ($now, $before) {
  return undef unless $before && $before != 0;
  return 0 + sprintf('%.1f', ($now - $before) / $before * 100);
}

sub _date ($s, $field) {
  my $t = eval { Time::Piece->strptime($s, '%Y-%m-%d') };
  StockFlow::Error->validation({$field => 'invalid'}) unless $t && $t->ymd eq $s;
  return $t;
}

sub _shift ($ymd, $days) {
  return (Time::Piece->strptime($ymd, '%Y-%m-%d') + $days * ONE_DAY)->ymd;
}

1;
