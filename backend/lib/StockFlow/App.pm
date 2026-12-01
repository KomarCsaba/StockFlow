package StockFlow::App;
use Mojo::Base 'Mojolicious', -signatures;

use Mojo::File qw(curfile);
use Scalar::Util qw(blessed);
use StockFlow::Database;
use StockFlow::Error;
use StockFlow::Repository::AuditRepository;
use StockFlow::Repository::CategoryRepository;
use StockFlow::Repository::OrderRepository;
use StockFlow::Repository::PartnerRepository;
use StockFlow::Repository::ProductRepository;
use StockFlow::Repository::ReportRepository;
use StockFlow::Repository::StockRepository;
use StockFlow::Repository::WarehouseRepository;
use StockFlow::Repository::UserRepository;
use StockFlow::Service::AuthService;
use StockFlow::Service::InventoryService;
use StockFlow::Service::OrderService;
use StockFlow::Service::PartnerService;
use StockFlow::Service::ProductService;
use StockFlow::Service::ReportService;
use StockFlow::Service::UserService;

our $VERSION = '0.1.0';

sub startup ($self) {
  $self->_configure;
  $self->_register_helpers;
  $self->_register_error_rendering;
  $self->_register_routes;
  push @{$self->commands->namespaces}, 'StockFlow::Command';
}

sub _configure ($self) {
  my %config = (
    database_url   => $ENV{STOCKFLOW_DATABASE_URL}
      // 'postgresql://stockflow:stockflow@localhost:5432/stockflow',
    secret         => $ENV{STOCKFLOW_SECRET},
    secure_cookies => $ENV{STOCKFLOW_SECURE_COOKIES} // ($self->mode eq 'production' ? 1 : 0),
    migrations_dir => $ENV{STOCKFLOW_MIGRATIONS_DIR}
      // curfile->dirname->dirname->sibling('migrations')->to_string,
  );

  if (!$config{secret}) {
    die "STOCKFLOW_SECRET must be set in production\n" if $self->mode eq 'production';
    $config{secret} = 'stockflow-development-secret-change-me';
  }
  $self->config(\%config);
  $self->secrets([$config{secret}]);

  my $sessions = $self->sessions;
  $sessions->cookie_name('stockflow_session');
  $sessions->default_expiration(8 * 3600);
  $sessions->samesite('Lax');
  $sessions->secure($config{secure_cookies} ? 1 : 0);
  # HttpOnly is always on for Mojolicious session cookies.
}

sub _register_helpers ($self) {
  my $db = StockFlow::Database->from_url($self->config->{database_url});
  $self->helper(db => sub { $db });

  $self->helper('repo.users' => sub ($c) { StockFlow::Repository::UserRepository->new(db => $c->db) });
  $self->helper('repo.audit' => sub ($c) { StockFlow::Repository::AuditRepository->new(db => $c->db) });
  $self->helper('repo.categories' => sub ($c) { StockFlow::Repository::CategoryRepository->new(db => $c->db) });
  $self->helper('repo.partners'   => sub ($c) { StockFlow::Repository::PartnerRepository->new(db => $c->db) });
  $self->helper('repo.products'   => sub ($c) { StockFlow::Repository::ProductRepository->new(db => $c->db) });

  my $auth;
  $self->helper('service.auth' => sub ($c) {
    $auth //= StockFlow::Service::AuthService->new(users => $c->repo->users, audit => $c->repo->audit);
  });

  $self->helper('repo.stock'      => sub ($c) { StockFlow::Repository::StockRepository->new(db => $c->db) });
  $self->helper('repo.warehouses' => sub ($c) { StockFlow::Repository::WarehouseRepository->new(db => $c->db) });
  $self->helper('service.inventory' => sub ($c) {
    StockFlow::Service::InventoryService->new(db => $c->db, stock => $c->repo->stock,
      warehouses => $c->repo->warehouses, audit => $c->repo->audit);
  });
  $self->helper('service.products' => sub ($c) {
    StockFlow::Service::ProductService->new(db => $c->db, products => $c->repo->products,
      categories => $c->repo->categories, audit => $c->repo->audit);
  });

  $self->helper('repo.orders' => sub ($c) { StockFlow::Repository::OrderRepository->new(db => $c->db) });
  $self->helper('service.orders' => sub ($c) {
    StockFlow::Service::OrderService->new(db => $c->db, orders => $c->repo->orders,
      stock => $c->repo->stock, audit => $c->repo->audit);
  });

  $self->helper('service.reports' => sub ($c) {
    StockFlow::Service::ReportService->new(reports => StockFlow::Repository::ReportRepository->new(db => $c->db));
  });

  $self->helper('service.users' => sub ($c) {
    StockFlow::Service::UserService->new(db => $c->db, users => $c->repo->users, audit => $c->repo->audit);
  });

  $self->helper('service.partners' => sub ($c) {
    StockFlow::Service::PartnerService->new(db => $c->db, partners => $c->repo->partners, audit => $c->repo->audit);
  });

  # Who is acting, for the audit trail; services never see the request.
  $self->helper(actor => sub ($c) {
    my $user = $c->current_user;
    return {user_id => $user ? $user->{id} : undef, ip => $c->tx->remote_address};
  });

  # Parsed JSON request body; anything but a JSON object is a 400.
  $self->helper(json_body => sub ($c) {
    my $body = $c->req->json;
    StockFlow::Error->bad_request('Request body must be a JSON object')
      unless ref $body eq 'HASH';
    return $body;
  });

  $self->helper(current_user => sub ($c) { $c->stash('stockflow.user') });

  $self->helper(audit => sub ($c, %event) {
    my $user = $c->current_user;
    $c->repo->audit->record(
      user_id    => $user ? $user->{id} : undef,
      ip_address => $c->tx->remote_address,
      %event
    );
  });
}

# Every error under /api is answered with the same JSON envelope:
#   { "error": { "code": "...", "message": "...", "details": {...} } }
sub _register_error_rendering ($self) {
  $self->hook(before_render => sub ($c, $args) {
    my $template = $args->{template} // return;
    return unless $c->req->url->path->to_string =~ m{^/api(?:/|$)};

    if ($template =~ /^not_found/) {
      $args->{status} = 404;
      $args->{json}   = {error => {code => 'not_found', message => 'Endpoint not found'}};
      return;
    }
    return unless $template =~ /^exception/;

    my $e = $c->stash('exception');
    if (blessed $e && $e->isa('StockFlow::Error')) {
      $args->{status} = $e->status;
      $args->{json}   = $e->to_json_body;
    }
    else {
      # Unexpected failure: log the detail, never leak it to the client.
      $c->app->log->error("Unhandled API exception: $e");
      $args->{status} = 500;
      $args->{json}   = {error => {code => 'internal_error', message => 'Internal server error'}};
    }
  });
}

sub _register_routes ($self) {
  my $r = $self->routes;
  $r->namespaces(['StockFlow::Controller']);

  my $api = $r->any('/api/v1')->under('/')->to('security#csrf_protect');

  # Public endpoints
  $api->get('/health')->to('health#show');
  $api->get('/auth/csrf')->to('auth#csrf');
  $api->post('/auth/login')->to('auth#login');
  $api->post('/auth/logout')->to('auth#logout');

  # Any signed-in user (read access)
  my $user = $api->under('/')->to('security#require_role', min_role => 'viewer');
  $user->get('/auth/me')->to('auth#me');
  $user->patch('/auth/me')->to('auth#update_me');
  $user->post('/auth/password')->to('auth#change_password');
  $user->get('/categories')->to('category#list');
  $user->get('/products')->to('product#list');
  $user->get('/products/<id:num>')->to('product#show');
  $user->get('/products/<id:num>/movements')->to('product#movements');
  $user->get('/warehouses')->to('inventory#warehouses');
  $user->get('/warehouses/<id:num>/stock')->to('inventory#warehouse_stock');
  $user->get('/stock/movements')->to('inventory#movements');
  $user->get('/partners')->to('partner#list');
  $user->get('/partners/<id:num>')->to('partner#show');
  $user->get('/orders')->to('order#list');
  $user->get('/dashboard')->to('report#dashboard');
  $user->get('/reports/sales')->to('report#sales');
  $user->get('/reports/inventory')->to('report#inventory');
  $user->get('/reports/sales/export')->to('report#sales_csv');
  $user->get('/reports/low-stock/export')->to('report#low_stock_csv');
  $user->get('/orders/<id:num>')->to('order#show');

  # Staff and admins (write access)
  my $admin = $api->under('/')->to('security#require_role', min_role => 'admin');
  $admin->get('/users')->to('user#list');
  $admin->post('/users')->to('user#create');
  $admin->patch('/users/<id:num>')->to('user#update');
  $admin->post('/users/<id:num>/password')->to('user#reset_password');

  my $staff = $api->under('/')->to('security#require_role', min_role => 'staff');
  $staff->post('/categories')->to('category#create');
  $staff->post('/products')->to('product#create');
  $staff->patch('/products/<id:num>')->to('product#update');
  $staff->post('/products/<id:num>/archive')->to('product#archive');
  $staff->post('/products/<id:num>/unarchive')->to('product#unarchive');
  $staff->delete('/products/<id:num>')->to('product#remove');
  $staff->post('/stock/receipts')->to('inventory#receive');
  $staff->post('/stock/transfers')->to('inventory#transfer');
  $staff->post('/stock/movements/<id:num>/corrections')->to('inventory#correct');
  $staff->post('/partners')->to('partner#create');
  $staff->patch('/partners/<id:num>')->to('partner#update');
  $staff->post('/partners/<id:num>/archive')->to('partner#archive');
  $staff->post('/partners/<id:num>/unarchive')->to('partner#unarchive');
  $staff->delete('/partners/<id:num>')->to('partner#remove');
  $staff->post('/orders')->to('order#create');
  $staff->patch('/orders/<id:num>')->to('order#update');
  $staff->post("/orders/<id:num>/$_")->to("order#$_") for qw(confirm start fulfil cancel);
  $staff->delete('/orders/<id:num>')->to('order#remove');

  # Unknown API paths get a JSON 404 instead of an HTML page
  $api->any('/*whatever')->to(cb => sub ($c) {
    $c->render(status => 404, json => {error => {code => 'not_found', message => 'Endpoint not found'}});
  });
}

1;
