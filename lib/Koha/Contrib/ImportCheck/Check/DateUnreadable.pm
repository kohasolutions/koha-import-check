package Koha::Contrib::ImportCheck::Check::DateUnreadable;

use strict;
use warnings;

use parent qw( Koha::Contrib::ImportCheck::Check );

sub code  { return 'date-unreadable' }
sub title { return 'A date that Koha cannot read' }

sub item {
    my ( $self, $item ) = @_;
    return map { $self->_judge( $_, $item->{$_} ) }
        grep { ( $self->profile->item_field($_)->{type} // q{} ) eq 'date' } sort keys %{$item};
}

sub _judge {
    my ( $self, $column, $value ) = @_;
    my ( $year, $month, $day, $rest ) = _parts($value);
    my $advice = 'Write the date as year-month-day, for example 2026-12-31.';
    if ( !defined $year || $self->profile->is_strict && $rest =~ /(?!\AT[0-9])[[:alpha:]]/ ) {
        my $stops = $self->profile->is_strict;
        return $self->finding(
            $column, $value,
            effect => $stops ? 'stops' : 'wrong',
            koha   => $stops
            ? "The import stops at this record: $column needs a date."
            : "Koha saves 0000-00-00 in $column, with no message.",
            advice => $advice,
        );
    }
    return                            if length $year == 4;
    $year += $year < 70 ? 2000 : 1900 if length $year == 2;
    return $self->finding(
        $column, $value,
        code   => 'date-short-year',
        title  => 'A date without the full year, which Koha may read wrongly',
        effect => 'wrong',
        koha   => sprintf( 'Koha reads it as %04d-%02d-%02d, with no message.', $year, $month, $day ),
        advice => $advice,
    );
}

# What the database takes for a date (tried on MariaDB): the year comes first, with any number of digits up to four, and one mark
# between the parts; or eight digits together, or six with a short year. After it a time may follow.
sub _parts {
    my ($value) = @_;
    my @found   = $value =~ /\A\s*([0-9]{1,4})[[:punct:]]([0-9]{1,2})[[:punct:]]([0-9]{1,2})(?![0-9])(.*)\z/s;
    @found = $value =~ /\A\s*([0-9]{4})([0-9]{2})([0-9]{2})((?:[0-9]{6})?(?![0-9]).*)\z/s if !@found;
    @found = $value =~ /\A\s*([0-9]{2})([0-9]{2})([0-9]{2})(?![0-9])(.*)\z/s              if !@found;
    return if !@found;
    my ( $year, $month, $day ) = @found;
    return if $month < 1 || $month > 12 || $day < 1 || $day > _days( $year, $month );
    return @found;
}

sub _days {
    my ( $year, $month ) = @_;
    return ( 31, 0, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 )[ $month - 1 ] if $month != 2;
    return $year % 4 == 0 && ( $year % 100 != 0 || $year % 400 == 0 ) ? 29 : 28;
}

1;

__END__

=encoding utf8

=head1 NAME

Koha::Contrib::ImportCheck::Check::DateUnreadable - item dates that the database cannot read

=head1 DESCRIPTION

Koha passes the date of an item to the database as it is. C<31/12/2020> becomes C<0000-00-00>, or stops the import when
C<strict_sql_modes> is 1. The database takes the first number for the year, so C<31/12/20> becomes C<2031-12-20> in both modes:
that is C<date-short-year>.

=head1 METHODS

=head2 code

=head2 title

=head2 item

=cut
