package StockFlow::Repository::CategoryRepository;
use Mojo::Base -base, -signatures;

has 'db';

sub list ($self) {
  return $self->db->select_all(q{
    SELECT c.id, c.name, c.description,
           count(p.id) FILTER (WHERE NOT p.is_archived)::int AS active_product_count
      FROM categories c
      LEFT JOIN products p ON p.category_id = c.id
     GROUP BY c.id
     ORDER BY lower(c.name)});
}

sub find ($self, $id) {
  return $self->db->select_one('SELECT id, name, description FROM categories WHERE id = ?', $id);
}

sub create ($self, %c) {
  return $self->db->select_one(
    'INSERT INTO categories (name, description) VALUES (?, ?) RETURNING id, name, description',
    @c{qw(name description)});
}

1;
