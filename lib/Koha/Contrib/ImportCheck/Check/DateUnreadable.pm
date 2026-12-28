package Koha::Contrib::ImportCheck::Check::DateUnreadable;

use strict;
use warnings;

use parent qw( Koha::Contrib::ImportCheck::Check );

use Time::Local qw( timegm );

sub code  { return 'date-unreadable' }
sub title { return 'A date that Koha cannot read' }

sub item {
    my ( $self, $item ) = @_;
    my $strict = $self->profile->is_strict;
    return map {
        $self->finding(
            $_, $item->{$_},
            effect => $strict ? 'stops' : 'wrong',
            koha   => $strict
            ? "The import stops at this record: $_ needs a date."
            : "Koha saves 0000-00-00 in $_, with no message.",
            advice => 'Write the date as year-month-day, for example 2026-12-31.',
        )
        }
        grep { ( $self->profile->item_field($_)->{type} // q{} ) eq 'date' && !_is_date( $item->{$_} ) }
        sort keys %{$item};
}

# What the database reads as a date: the year first with four digits, any separator, or eight digits together.
sub _is_date {
    my ($value) = @_;
    my ( $year, $month, $day ) = $value =~ /\A\s*(\d{4})\D(\d{1,2})\D(\d{1,2})(?:\D.*)?\z/s;
    ( $year, $month, $day ) = $value =~ /\A\s*(\d{4})(\d{2})(\d{2})(?:\D.*)?\z/s if !defined $year;
    return 0 if !$year || $year == 0;
    return eval { timegm( 0, 0, 0, $day, $month - 1, $year ); 1 } ? 1 : 0;
}

1;

__END__

=encoding utf8

=head1 NAME

Koha::Contrib::ImportCheck::Check::DateUnreadable - item dates that the database cannot read

=head1 DESCRIPTION

Koha passes the date of an item to the database as it is. C<31/12/2020> becomes C<0000-00-00>, or stops the import when
C<strict_sql_modes> is 1.

=head1 METHODS

=head2 code

=head2 title

=head2 item

=cut
