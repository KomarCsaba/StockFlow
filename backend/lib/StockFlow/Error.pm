package StockFlow::Error;
use Mojo::Base 'Mojo::Exception', -signatures;

# Domain/API error with an HTTP status and a stable machine-readable code.
# Extends Mojo::Exception so Mojolicious passes it through untouched to the
# exception renderer, where StockFlow::App turns it into a JSON error body.

has status  => 500;
has code    => 'internal_error';
has details => undef;

sub throw ($class, $status, $code, $message, $details = undef) {
  die $class->new($message)->status($status)->code($code)->details($details);
}

sub bad_request ($class, $message, $details = undef) {
  $class->throw(400, 'bad_request', $message, $details);
}

sub validation ($class, $details, $message = 'Validation failed') {
  $class->throw(422, 'validation_failed', $message, $details);
}

sub unauthorized ($class, $message = 'Authentication required') {
  $class->throw(401, 'unauthorized', $message);
}

sub forbidden ($class, $message = 'You do not have permission to perform this action') {
  $class->throw(403, 'forbidden', $message);
}

sub not_found ($class, $message = 'Resource not found') {
  $class->throw(404, 'not_found', $message);
}

sub conflict ($class, $code, $message, $details = undef) {
  $class->throw(409, $code, $message, $details);
}

sub to_json_body ($self) {
  my $body = {code => $self->code, message => $self->message};
  $body->{details} = $self->details if defined $self->details;
  return {error => $body};
}

1;
