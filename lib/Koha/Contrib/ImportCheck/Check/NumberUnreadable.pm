package Koha::Contrib::ImportCheck::Check::NumberUnreadable;

use strict;
use warnings;

use parent qw( Koha::Contrib::ImportCheck::Check );

use Scalar::Util qw( looks_like_number );

sub code  { return 'number-unreadable' }
sub title { return 'Text where Koha needs a number' }

sub item {
    my ( $self, $item ) = @_;
    return map { $self->_judge( $_, $item->{$_} ) }
        grep { ( $self->profile->item_field($_)->{type} // q{} ) =~ /\A(?:integer|decimal)\z/ } sort keys %{$item};
}

sub _judge {
    my ( $self, $column, $value ) = @_;
    my $field = $self->profile->item_field($column);
    if ( looks_like_number($value) && $value !~ /[0-9]/ )
    {    # Inf, NaN: Koha takes it for a number, the database does not
        return $self->finding(
            $column, $value,
            effect => $self->profile->is_strict ? 'stops' : 'wrong',
            koha   => $self->profile->is_strict
            ? "The import stops at this record: $column needs a number."
            : "Koha saves 0 in $column, with no message.",
            advice => 'Correct the number in the file.',
        );
    }
    if ( !looks_like_number($value) ) {
        return $self->finding(
            $column, $value,
            effect => 'wrong',
            koha   => $field->{nullable} ? "Koha leaves $column empty, with no message."
            : "Koha saves 0 in $column, with no message.",
            advice => $field->{type} eq 'decimal' ? 'Write only the number, with a point for the decimals: 1250.50.'
            : 'Write the number of the status, not its name.',
        );
    }
    my $sign    = $value < 0 ? -1 : 1;
    my $rounded = $field->{type} eq 'decimal' ? sprintf '%.2f', $value + $sign * 1e-9 : int( $value + $sign * 0.5 );
    return if $rounded >= $field->{min} && $rounded <= $field->{max};
    my $kept = $rounded < $field->{min} ? $field->{min} : $field->{max};
    return $self->finding(
        $column, $value,
        code   => 'number-too-big',
        title  => 'A number that is too big',
        effect => $self->profile->is_strict ? 'stops' : 'wrong',
        koha   => $self->profile->is_strict
        ? "The import stops at this record: $column holds $field->{min} to $field->{max}."
        : "Koha saves $kept in $column, with no message.",
        advice => 'Correct the number in the file.',
    );
}

1;

__END__

=encoding utf8

=head1 NAME

Koha::Contrib::ImportCheck::Check::NumberUnreadable - prices, statuses and counts that Koha cannot use

=head1 DESCRIPTION

Gives C<number-unreadable> for text, and C<number-too-big> for a number the column cannot hold.

=head1 METHODS

=head2 code

=head2 title

=head2 item

=cut
