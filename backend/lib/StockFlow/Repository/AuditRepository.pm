package StockFlow::Repository::AuditRepository;
use Mojo::Base -base, -signatures;

use Mojo::JSON qw(encode_json);

has 'db';

sub record ($self, %event) {
  $self->db->execute(
    'INSERT INTO audit_events (user_id, event_type, entity_type, entity_id, payload, ip_address)
     VALUES (?, ?, ?, ?, ?::jsonb, ?::inet)',
    $event{user_id}, $event{event_type}, $event{entity_type}, $event{entity_id},
    encode_json($event{payload} // {}), $event{ip_address}
  );
}

1;
