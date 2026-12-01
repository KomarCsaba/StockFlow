package StockFlow::Validator;
use Mojo::Base -strict, -signatures;

use Exporter qw(import);
use Scalar::Util qw(looks_like_number);
use StockFlow::Error;

our @EXPORT_OK = qw(validate);

# Small, explicit input validator for JSON bodies.
#
#   my $clean = validate($body, {
#     sku  => {type => 'string', required => 1, max => 32, uppercase => 1, pattern => qr/.../},
#     sale_price => {type => 'money', default => '0'},
#   }, partial => $is_patch);
#
# Returns a hash of normalised values; throws a 422 StockFlow::Error whose
# details map field => error code ('required', 'too_long', 'invalid', ...).
# With partial => 1 (PATCH) only the fields present in the input are checked.

my %CHECK = (
  string  => \&_string,
  text    => \&_string,
  int     => \&_int,
  id      => \&_id,
  money   => \&_money,
  bool    => \&_bool,
  email   => \&_email,
  enum    => \&_enum,
);

sub validate ($input, $spec, %opt) {
  StockFlow::Error->bad_request('Request body must be a JSON object') unless ref $input eq 'HASH';

  my (%clean, %errors);
  for my $field (sort keys %$spec) {
    my $rule = $spec->{$field};
    my $present = exists $input->{$field};
    next if $opt{partial} && !$present;

    my $value = $input->{$field};
    $value = _trim($value) if defined $value && !ref $value;
    if (!defined $value || (!ref $value && $value eq '')) {
      # Empty value: required fields fail; fields with a default get it on
      # create, but on update clearing them is an error (they are NOT NULL).
      if ($rule->{required} || ($opt{partial} && exists $rule->{default})) {
        $errors{$field} = 'required';
      }
      else {
        $clean{$field} = exists $rule->{default} ? $rule->{default} : undef;
      }
      next;
    }

    my $check = $CHECK{$rule->{type}} or die "Unknown validation type $rule->{type}";
    my ($ok, $result) = $check->($value, $rule);
    if ($ok) { $clean{$field} = $result } else { $errors{$field} = $result }
  }

  if (%errors) { StockFlow::Error->validation(\%errors) }
  if ($opt{partial} && !%clean && !$opt{allow_empty}) {
    StockFlow::Error->validation({_body => 'no_fields'}, 'Nothing to update');
  }
  return \%clean;
}

sub _trim ($v) { $v =~ s/^\s+|\s+$//gr }

sub _string ($v, $rule) {
  return (0, 'invalid') if ref $v;
  $v = uc $v if $rule->{uppercase};
  return (0, 'too_long')  if $rule->{max} && length $v > $rule->{max};
  return (0, 'too_short') if $rule->{min} && length $v < $rule->{min};
  return (0, 'invalid')   if $rule->{pattern} && $v !~ $rule->{pattern};
  return (1, $v);
}

sub _int ($v, $rule) {
  return (0, 'invalid') if ref $v || $v !~ /^-?\d{1,9}$/;
  return (0, 'too_small') if defined $rule->{min} && $v < $rule->{min};
  return (0, 'too_large') if defined $rule->{max} && $v > $rule->{max};
  return (1, 0 + $v);
}

sub _id ($v, $rule) {
  return (0, 'invalid') if ref $v || $v !~ /^[1-9]\d{0,17}$/;
  return (1, 0 + $v);
}

# Money travels as a decimal string to avoid binary floating point. JSON
# numbers are accepted too, as long as they have at most two decimals.
sub _money ($v, $rule) {
  return (0, 'invalid') if ref $v || !looks_like_number($v) || $v !~ /^\d{1,12}(?:\.\d{1,2})?$/;
  my ($int, $frac) = split /\./, $v;
  $frac = substr(($frac // '') . '00', 0, 2);
  return (1, (0 + $int) . ".$frac");
}

sub _bool ($v, $rule) {
  return (1, $v ? 1 : 0) if ref $v && (ref $v eq 'JSON::PP::Boolean' || ref $v eq 'Mojo::JSON::_Bool');
  return (1, $v) if !ref $v && ($v eq '0' || $v eq '1');
  return (0, 'invalid');
}

sub _email ($v, $rule) {
  return (0, 'invalid')  if ref $v || $v !~ /^[^@\s]+@[^@\s]+\.[^@\s]+$/;
  return (0, 'too_long') if length $v > ($rule->{max} // 254);
  return (1, lc $v);
}

sub _enum ($v, $rule) {
  return (0, 'invalid') if ref $v || !grep { $_ eq $v } @{$rule->{values}};
  return (1, $v);
}

1;
