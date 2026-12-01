package StockFlow::Seed;
use Mojo::Base -base, -signatures;

use List::Util qw(min);
use Math::BigFloat;
use StockFlow::Password qw(hash_password);

# Determinisztikus, kitalált demóadatokat tölt be: felhasználók, termékkatalógus,
# raktárak, partnerek, készletmozgás-napló és kb. 90 napnyi vevői rendelés.
#
# A mozgásnapló belsőleg konzisztens: minden (termék, raktár) párra
# SUM(stock_movements.quantity) = stock_balances.quantity_on_hand, a
# quantity_reserved pedig megegyezik az aktív foglalások összegével. A seed
# commit előtt mindkét invariánst ellenőrzi.

has 'db';
has demo_password => 'demo1234';
has log           => sub { sub { } };

my @USERS = (
  ['admin@stockflow.local',      'Kovács Anna',  'admin'],
  ['munkatars@stockflow.local',  'Nagy Péter',   'staff'],
  ['megtekinto@stockflow.local', 'Szabó Eszter', 'viewer'],
);

my @WAREHOUSES = (
  ['BUD', 'Budapest — Központi raktár',  'Budapest'],
  ['DEB', 'Debrecen — Regionális raktár', 'Debrecen'],
  ['SZE', 'Szeged — Regionális raktár',   'Szeged'],
);

my @CATEGORIES = (
  'Monitorok', 'Billentyűzetek és egerek', 'Laptopok', 'Hálózati eszközök',
  'Adattárolók', 'Kábelek és kiegészítők', 'Audio',
);

# cikkszám, név, kategória, beszerzési ár, eladási ár, újrarendelési szint,
# célkészlet [BUD, DEB, SZE]
my @PRODUCTS = (
  ['MON-001', 'Samsung 27" Monitor',             'Monitorok',                 52000,  69990, 10, [10, 5, 3]],
  ['KEY-002', 'Logitech MX Keys',                'Billentyűzetek és egerek',  31000,  42990,  8, [12, 5, 3]],
  ['MOU-003', 'Logitech MX Master 3S',           'Billentyűzetek és egerek',  26500,  36990,  8, [0, 0, 0]],
  ['MON-004', 'Dell UltraSharp U2724D',          'Monitorok',                128000, 164990,  4, [6, 2, 2]],
  ['MON-005', 'LG 34" UltraWide Monitor',        'Monitorok',                 98000, 129990,  3, [4, 1, 0]],
  ['KEY-006', 'Keychron K2 Pro',                 'Billentyűzetek és egerek',  29000,  39990,  5, [8, 3, 2]],
  ['MOU-007', 'Logitech M185 vezeték nélküli egér', 'Billentyűzetek és egerek', 3200,  5490, 30, [80, 40, 30]],
  ['LAP-008', 'Lenovo ThinkPad E14 Gen 5',       'Laptopok',                 248000, 319990,  3, [5, 2, 1]],
  ['LAP-009', 'Dell Latitude 5440',              'Laptopok',                 289000, 369990,  3, [3, 1, 1]],
  ['LAP-010', 'HP ProBook 450 G10',              'Laptopok',                 262000, 339990,  3, [2, 0, 0]],
  ['NET-011', 'TP-Link Archer AX55 router',      'Hálózati eszközök',         21000,  28990,  6, [15, 6, 4]],
  ['NET-012', 'Ubiquiti UniFi U6 Lite AP',       'Hálózati eszközök',         36000,  47990,  4, [7, 2, 0]],
  ['NET-013', 'TP-Link TL-SG108 switch',         'Hálózati eszközök',          7200,  10990, 10, [25, 10, 8]],
  ['STO-014', 'Samsung 990 PRO 1TB SSD',         'Adattárolók',               38000,  49990,  6, [14, 4, 4]],
  ['STO-015', 'WD Elements 4TB külső HDD',       'Adattárolók',               34000,  44990,  5, [9, 3, 2]],
  ['STO-016', 'SanDisk Ultra 128GB pendrive',    'Adattárolók',                3100,   4990, 25, [60, 30, 20]],
  ['CAB-017', 'USB-C – HDMI kábel 2 m',          'Kábelek és kiegészítők',     2100,   3990, 20, [45, 20, 15]],
  ['CAB-018', 'Cat6 patchkábel 3 m',             'Kábelek és kiegészítők',      690,   1290, 50, [200, 80, 60]],
  ['CAB-019', 'USB-C hub, 7 portos',             'Kábelek és kiegészítők',    11500,  16990,  8, [3, 1, 0]],
  ['AUD-020', 'Jabra Evolve2 55 headset',        'Audio',                     62000,  84990,  4, [6, 2, 1]],
  ['AUD-021', 'Logitech H390 USB headset',       'Audio',                      9800,  14990, 10, [4, 2, 1]],
  ['MON-022', 'Philips 24" irodai monitor',      'Monitorok',                 41000,  54990,  6, [0, 1, 0]],
);

# Archivált termék: a múltbeli adatok miatt megmarad, de az aktív listákban nem látszik.
my @ARCHIVED_PRODUCTS = (
  ['ACC-023', 'Webkamera-tartó (kifutott modell)', 'Kábelek és kiegészítők', 1500, 2990, 0],
);

# típus, név, adószám, e-mail, telefon, kapcsolattartó, irányítószám, város, cím
my @PARTNERS = (
  [customer => 'Tech Solutions Kft.',          '10000001-2-41', 'beszerzes@techsolutions.example', '+36 1 555 0101', 'Varga Tamás',   '1117', 'Budapest',     'Infopark sétány 1.'],
  [customer => 'Digitális Iroda Zrt.',         '10000002-2-42', 'it@digitalisiroda.example',       '+36 1 555 0102', 'Fekete Júlia',  '1062', 'Budapest',     'Andrássy út 50.'],
  [customer => 'Alföld Informatika Bt.',       '10000003-1-03', 'rendeles@alfoldinfo.example',     '+36 76 555 010', 'Tóth Gergely',  '6000', 'Kecskemét',    'Rákóczi út 12.'],
  [customer => 'Duna Office Kft.',             '10000004-2-13', 'office@dunaoffice.example',       '+36 26 555 011', 'Molnár Zsófia', '2000', 'Szentendre',   'Dunakorzó 8.'],
  [customer => 'Pannon Rendszerház Kft.',      '10000005-2-19', 'info@pannonrh.example',           '+36 88 555 012', 'Balogh Ádám',   '8200', 'Veszprém',     'Óváros tér 3.'],
  [customer => 'Tisza Mérnökiroda Kft.',       '10000006-2-06', 'iroda@tiszamernok.example',       '+36 62 555 013', 'Kiss Réka',     '6720', 'Szeged',       'Kárász utca 9.'],
  [customer => 'Kelet-Net Kft.',               '10000007-2-09', 'beszerzes@keletnet.example',      '+36 52 555 014', 'Horváth Bence', '4024', 'Debrecen',     'Piac utca 21.'],
  [customer => 'Horizont Oktatási Központ Kft.', '10000008-2-05', 'gazdasagi@horizont.example',   '+36 46 555 015', 'Papp Dóra',     '3525', 'Miskolc',      'Széchenyi István út 30.'],
  [supplier => 'TechImport Hungária Kft.',     '20000001-2-44', 'sales@techimport.example',        '+36 1 555 0201', 'Lakatos Zoltán','1097', 'Budapest',     'Gubacsi út 6.'],
  [supplier => 'NetLine Nagykereskedés Kft.',  '20000002-2-13', 'order@netline.example',           '+36 23 555 020', 'Simon Krisztina','2040', 'Budaörs',     'Szabadság út 117.'],
  [supplier => 'Mega Disztribúció Zrt.',       '20000003-2-41', 'b2b@megadisztri.example',         '+36 1 555 0203', 'Oláh Márton',   '1138', 'Budapest',     'Váci út 140.'],
  [both     => 'Partner IT Szolgáltató Kft.',  '30000001-2-03', 'hello@partnerit.example',         '+36 30 555 0301','Németh Lilla',  '6000', 'Kecskemét',    'Csányi János krt. 4.'],
);

sub run ($self, %opt) {
  my $db = $self->db;
  $db->txn(sub ($dbh) {
    if ($opt{reset}) { $self->_truncate_all }
    elsif ($db->select_value('SELECT count(*) FROM users')) {
      die "Database already contains data. Use --reset to wipe and reseed it.\n";
    }

    srand(2026);    # determinisztikus „véletlen” rendelési előzmények
    my $ids = {};
    $self->_insert_users($ids);
    $self->_insert_master_data($ids);
    my $plan = $self->_plan_orders($ids);
    $self->_insert_stock($ids, $plan);
    $self->_insert_orders($ids, $plan);
    $self->_verify_invariants;

    $db->execute(q{INSERT INTO audit_events (user_id, event_type, payload)
                   VALUES (?, 'system.seed', '{"source":"bin/stockflow seed"}')}, $ids->{user}{admin});
  });
}

sub _truncate_all ($self) {
  $self->log->('wiping existing data');
  $self->db->execute(q{
    TRUNCATE audit_events, stock_reservations, sales_order_items, sales_orders,
             stock_movements, stock_balances, products, categories, partners,
             warehouses, users
    RESTART IDENTITY CASCADE});
  $self->db->execute(q{ALTER SEQUENCE sales_order_number_seq RESTART WITH 1});
}

sub _insert_users ($self, $ids) {
  local $ENV{STOCKFLOW_ARGON2_MEMORY} = $ENV{STOCKFLOW_ARGON2_MEMORY} // '64M';
  my $hash = hash_password($self->demo_password);
  for my $u (@USERS) {
    my ($email, $name, $role) = @$u;
    $ids->{user}{$role} = $self->db->select_value(
      'INSERT INTO users (email, full_name, password_hash, role) VALUES (?, ?, ?, ?) RETURNING id',
      $email, $name, $hash, $role);
  }
  $self->log->(scalar(@USERS) . ' users');
}

sub _insert_master_data ($self, $ids) {
  my $db = $self->db;

  for my $w (@WAREHOUSES) {
    $ids->{warehouse}{$w->[0]} = $db->select_value(
      q{INSERT INTO warehouses (code, name, city, created_at)
        VALUES (?, ?, ?, now() - interval '120 days') RETURNING id}, @$w);
  }

  for my $name (@CATEGORIES) {
    $ids->{category}{$name} = $db->select_value(
      q{INSERT INTO categories (name, created_at) VALUES (?, now() - interval '120 days') RETURNING id},
      $name);
  }

  for my $p (@PRODUCTS, @ARCHIVED_PRODUCTS) {
    my ($sku, $name, $cat, $buy, $sell, $reorder) = @$p;
    my $archived = !$p->[6];
    $ids->{product}{$sku} = $db->select_value(
      q{INSERT INTO products (sku, name, category_id, purchase_price, sale_price, reorder_level,
                              is_archived, archived_at, created_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, CASE WHEN ? THEN now() - interval '30 days' END,
                now() - interval '110 days')
        RETURNING id},
      $sku, $name, $ids->{category}{$cat}, $buy, $sell, $reorder,
      ($archived ? 1 : 0), ($archived ? 1 : 0));
  }
  # Néhány termék frissen felvettnek számít, hogy az „e havi új termékek” ne legyen üres.
  $db->execute(q{UPDATE products SET created_at = now() - interval '6 days'
                 WHERE sku IN ('MON-022', 'AUD-021', 'CAB-019')});

  for my $p (@PARTNERS) {
    my ($type, $name, @rest) = @$p;
    $ids->{partner}{$name} = $db->select_value(
      q{INSERT INTO partners (partner_type, name, tax_number, email, phone, contact_name,
                              postal_code, city, address_line, created_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, now() - interval '115 days') RETURNING id},
      $type, $name, @rest);
  }
  push @{$ids->{customers}}, map { $_->[1] } grep { $_->[0] ne 'supplier' } @PARTNERS;
  push @{$ids->{suppliers}}, map { $_->[1] } grep { $_->[0] ne 'customer' } @PARTNERS;
  $self->log->(sprintf '%d warehouses, %d categories, %d products, %d partners',
    scalar @WAREHOUSES, scalar @CATEGORIES, @PRODUCTS + @ARCHIVED_PRODUCTS, scalar @PARTNERS);
}

# Először memóriában állítjuk össze a rendelési előzményeket. A bevételezéseket
# ebből vezetjük le, hogy a végső fizikai készlet pontosan a célértéket adja.
sub _plan_orders ($self, $ids) {
  my %product = map { $_->[0] => $_ } @PRODUCTS;
  my %target;    # "$sku/$wh" => cél fizikai készlet
  for my $p (@PRODUCTS) {
    my $i = 0;
    $target{"$p->[0]/$_"} = $p->[6][$i++] for map { $_->[0] } @WAREHOUSES;
  }

  my (%issued, %reserved, @orders);
  my @customers = @{$ids->{customers}};

  my $add_line = sub ($order, $sku, $qty) {
    my $key = "$sku/$order->{warehouse}";
    return if grep { $_->{sku} eq $sku } @{$order->{lines}};
    if ($order->{status} =~ /^(?:confirmed|fulfilling)$/) {
      return if ($reserved{$key} // 0) + $qty > $target{$key};
      $reserved{$key} += $qty;
    }
    $issued{$key} += $qty if $order->{status} eq 'fulfilled';
    push @{$order->{lines}}, {sku => $sku, qty => $qty, price => $product{$sku}[4]};
  };

  # A specifikációban szereplő kiemelt mintarendelés.
  my $featured = {customer => 'Tech Solutions Kft.', warehouse => 'BUD', status => 'confirmed',
    age_min => 2 * 1440 + 300, lines => [], notes => 'Irodai munkaállomások bővítése'};
  $add_line->($featured, 'MON-001', 2);
  $add_line->($featured, 'KEY-002', 3);
  push @orders, $featured;

  # Néhány rögzített friss rendelés, hogy minden állapot megjelenjen a dashboardon.
  for my $fixed (
    ['Kelet-Net Kft.',          'DEB', 'draft',      90,   [['NET-011', 2], ['CAB-018', 20]]],
    ['Duna Office Kft.',        'BUD', 'draft',      200,  [['LAP-008', 1], ['MOU-007', 5]]],
    ['Tisza Mérnökiroda Kft.',  'SZE', 'fulfilling', 1300, [['STO-014', 2], ['CAB-017', 4]]],
    ['Digitális Iroda Zrt.',    'BUD', 'confirmed',  700,  [['AUD-020', 2], ['NET-012', 1]]],
  ) {
    my ($customer, $wh, $status, $age, $lines) = @$fixed;
    my $order = {customer => $customer, warehouse => $wh, status => $status, age_min => $age, lines => []};
    $add_line->($order, @$_) for @$lines;
    push @orders, $order;
  }

  my @orderable = grep { $_ ne 'MOU-003' } map { $_->[0] } @PRODUCTS;
  for my $n (1 .. 40) {
    my $days = int(rand(88)) + 1;
    my $status
      = $days <= 3  ? (qw(draft confirmed fulfilling fulfilled))[int rand 4]
      : $days <= 10 ? (qw(confirmed fulfilled fulfilled fulfilled cancelled))[int rand 5]
      :               (rand() < 0.88 ? 'fulfilled' : 'cancelled');
    $days = 2 if $status eq 'fulfilled' && $days < 2;

    my $wh    = rand() < 0.6 ? 'BUD' : rand() < 0.5 ? 'DEB' : 'SZE';
    my $order = {
      customer  => $customers[int rand @customers],
      warehouse => $wh,
      status    => $status,
      age_min   => $days * 1440 - (8 + int rand 9) * 60 - int rand 60,
      lines     => [],
      was_confirmed => ($status eq 'cancelled' && rand() < 0.5) ? 1 : 0,
    };
    for (1 .. 1 + int rand 3) {
      my $sku   = $orderable[int rand @orderable];
      my $cheap = $product{$sku}[4] < 20000;
      my $qty   = $cheap ? 2 + int rand 9 : 1 + int rand 3;
      $add_line->($order, $sku, $qty);
    }
    push @orders, $order if @{$order->{lines}};
  }

  @orders = sort { $b->{age_min} <=> $a->{age_min} } @orders;    # a legrégebbi elöl
  return {orders => \@orders, target => \%target, issued => \%issued, reserved => \%reserved};
}

sub _insert_stock ($self, $ids, $plan) {
  my $db    = $self->db;
  my $admin = $ids->{user}{admin};
  my $staff = $ids->{user}{staff};
  my %net   = %{$plan->{target}};    # folyamatosan számolt „ennyit kell lefednie a bevételezésnek”
  $net{$_} += $plan->{issued}{$_} for keys %{$plan->{issued}};

  my $movement = sub (%m) {
    return $db->select_value(
      q{INSERT INTO stock_movements (product_id, warehouse_id, movement_type, quantity, reason,
                                     reference_type, reference_id, transfer_group,
                                     corrects_movement_id, created_by, created_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, now() - make_interval(mins => ?)) RETURNING id},
      $ids->{product}{$m{sku}}, $ids->{warehouse}{$m{wh}}, $m{type}, $m{qty}, $m{reason},
      $m{ref_type}, $m{ref_id}, $m{group}, $m{corrects}, $m{by} // $staff, $m{age_min});
  };

  # Raktárak közötti átvezetés 30 napja: BUD -> DEB, 4 db switch.
  my $group = $db->select_value('SELECT gen_random_uuid()');
  $movement->(sku => 'NET-013', wh => 'BUD', type => 'transfer_out', qty => -4, group => $group,
    reason => 'Áthelyezés Debrecenbe (regionális hiány)', age_min => 30 * 1440);
  $movement->(sku => 'NET-013', wh => 'DEB', type => 'transfer_in', qty => 4, group => $group,
    reason => 'Áthelyezés Budapestről', age_min => 30 * 1440);
  $net{'NET-013/BUD'} += 4;
  $net{'NET-013/DEB'} -= 4;

  # Nyitó bevételezések 95 napja, a szállítók között szétosztva.
  my @suppliers = @{$ids->{suppliers}};
  my $i = 0;
  for my $key (sort keys %net) {
    next unless $net{$key} > 0;
    my ($sku, $wh) = split m{/}, $key;
    my $supplier = $suppliers[$i++ % @suppliers];
    $movement->(sku => $sku, wh => $wh, type => 'receipt', qty => $net{$key}, by => $admin,
      reason => 'Nyitókészlet bevételezése', ref_type => 'partner',
      ref_id => $ids->{partner}{$supplier}, age_min => 95 * 1440);
  }

  # Egy hibás bevételezés és a korrekciója: a mozgásnaplót soha nem módosítjuk.
  my $wrong = $movement->(sku => 'CAB-018', wh => 'SZE', type => 'receipt', qty => 10,
    reason => 'Bevételezés (szállítólevél: SZL-2026-0412)', ref_type => 'partner',
    ref_id => $ids->{partner}{'NetLine Nagykereskedés Kft.'}, age_min => 20 * 1440);
  $movement->(sku => 'CAB-018', wh => 'SZE', type => 'correction', qty => -10, corrects => $wrong,
    reason => 'Téves bevételezés sztornója: a tétel nem érkezett meg', by => $admin,
    age_min => 20 * 1440 - 90);

  # Egyenlegsorok minden olyan termék–raktár párra, amelynek valaha volt mozgása.
  $db->execute(q{
    INSERT INTO stock_balances (product_id, warehouse_id, quantity_on_hand)
    SELECT product_id, warehouse_id, 0 FROM stock_movements GROUP BY 1, 2});
  $self->log->('stock ledger: receipts, transfer, correction');
}

sub _insert_orders ($self, $ids, $plan) {
  my $db = $self->db;
  my ($n, %count) = (0);

  for my $o (@{$plan->{orders}}) {
    my $number = sprintf 'ORD-2026-%03d', ++$n;
    my $status = $o->{status};
    my $age    = $o->{age_min};
    # Decimális aritmetika, ugyanúgy, mint az adatbázis NUMERIC sorösszegei. Azért
    # itt számolunk, mert egy utólagos UPDATE a trigger miatt felülírná a
    # demóadathoz beállított updated_at értéket.
    my $total = Math::BigFloat->new(0);
    $total->badd(Math::BigFloat->new($_->{price})->bmul($_->{qty})) for @{$o->{lines}};
    my $confirm_age = $age - 120;
    my $close_age   = $status eq 'fulfilled' ? $age - 1440 : $age - 300;

    my $order_id = $db->select_value(
      q{INSERT INTO sales_orders (order_number, customer_id, warehouse_id, status, notes,
                                  total_amount, created_by, confirmed_at, fulfilled_at,
                                  cancelled_at, created_at, updated_at)
        VALUES (?, ?, ?, ?, ?, ?, ?,
                CASE WHEN ? THEN now() - make_interval(mins => ?) END,
                CASE WHEN ? THEN now() - make_interval(mins => ?) END,
                CASE WHEN ? THEN now() - make_interval(mins => ?) END,
                now() - make_interval(mins => ?), now() - make_interval(mins => ?))
        RETURNING id},
      $number, $ids->{partner}{$o->{customer}}, $ids->{warehouse}{$o->{warehouse}}, $status,
      $o->{notes}, $total->bfround(-2)->bstr, $ids->{user}{staff},
      ($status ne 'draft' && !($status eq 'cancelled' && !$o->{was_confirmed})) ? 1 : 0, $confirm_age,
      ($status eq 'fulfilled' ? 1 : 0), $close_age,
      ($status eq 'cancelled' ? 1 : 0), $close_age,
      $age, min($age, $close_age));
    $count{$status}++;

    for my $line (@{$o->{lines}}) {
      my $product_id   = $ids->{product}{$line->{sku}};
      my $warehouse_id = $ids->{warehouse}{$o->{warehouse}};
      my $item_id = $db->select_value(
        'INSERT INTO sales_order_items (order_id, product_id, quantity, unit_price)
         VALUES (?, ?, ?, ?) RETURNING id', $order_id, $product_id, $line->{qty}, $line->{price});

      my $reservation_status
        = $status =~ /^(?:confirmed|fulfilling)$/ ? 'active'
        : $status eq 'fulfilled'                 ? 'consumed'
        : ($status eq 'cancelled' && $o->{was_confirmed}) ? 'released'
        :                                           undef;
      next unless $reservation_status;

      # Felszabadított foglalásnál előfordulhat, hogy a termék–raktár párnak még
      # nincs egyenlegsora (sosem volt mozgása); ilyenkor üresen létrehozzuk.
      $db->execute(q{INSERT INTO stock_balances (product_id, warehouse_id) VALUES (?, ?)
                     ON CONFLICT DO NOTHING}, $product_id, $warehouse_id);
      $db->execute(
        q{INSERT INTO stock_reservations (order_id, order_item_id, product_id, warehouse_id,
                                          quantity, status, created_at, closed_at)
          VALUES (?, ?, ?, ?, ?, ?, now() - make_interval(mins => ?),
                  CASE WHEN ? THEN now() - make_interval(mins => ?) END)},
        $order_id, $item_id, $product_id, $warehouse_id, $line->{qty}, $reservation_status,
        $confirm_age, ($reservation_status eq 'active' ? 0 : 1), $close_age);

      next unless $status eq 'fulfilled';
      $db->execute(
        q{INSERT INTO stock_movements (product_id, warehouse_id, movement_type, quantity, reason,
                                       reference_type, reference_id, created_by, created_at)
          VALUES (?, ?, 'issue', ?, ?, 'sales_order', ?, ?, now() - make_interval(mins => ?))},
        $product_id, $warehouse_id, -$line->{qty}, "Rendelés teljesítése: $number", $order_id,
        $ids->{user}{staff}, $close_age);
    }
  }
  $db->execute(q{SELECT setval('sales_order_number_seq', ?)}, $n);

  # Az egyenlegeket a mozgásnaplóból és az aktív foglalásokból számoljuk ki.
  $db->execute(q{
    UPDATE stock_balances b
       SET quantity_on_hand  = COALESCE((SELECT sum(m.quantity) FROM stock_movements m
                                          WHERE m.product_id = b.product_id
                                            AND m.warehouse_id = b.warehouse_id), 0),
           quantity_reserved = COALESCE((SELECT sum(r.quantity) FROM stock_reservations r
                                          WHERE r.product_id = b.product_id
                                            AND r.warehouse_id = b.warehouse_id
                                            AND r.status = 'active'), 0)});
  $self->log->(sprintf '%d sales orders (%s)', $n,
    join ', ', map {"$_: $count{$_}"} sort keys %count);
}

sub _verify_invariants ($self) {
  my $bad = $self->db->select_all(q{
    SELECT b.product_id, b.warehouse_id
      FROM stock_balances b
      LEFT JOIN (SELECT product_id, warehouse_id, sum(quantity) AS qty
                   FROM stock_movements GROUP BY 1, 2) m USING (product_id, warehouse_id)
     WHERE b.quantity_on_hand <> COALESCE(m.qty, 0)});
  die "Seed invariant violated: ledger and balances disagree\n" if @$bad;
}

1;
