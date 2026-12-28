package Koha::Contrib::ImportCheck::Check::RecordValueTooLong;

use strict;
use warnings;

use parent qw( Koha::Contrib::ImportCheck::Check );

sub code  { return 'record-value-too-long' }
sub title { return 'A value of the record longer than Koha can hold' }

sub record {
    my ( $self, $read ) = @_;
    my $fields = $self->profile->record_fields;
    my @findings;
    for my $column ( sort keys %{ $read->{values} } ) {
        my $value = $read->{values}{$column};
        my $max   = $fields->{$column}{max_length};
        ( my $counted = $value ) =~ s/ +\z//;
        next if length $counted <= $max;
        push @findings,
            $self->record_finding(
            field  => join( ', ', @{ $fields->{$column}{from} } ),
            value  => $value,
            effect => !$self->profile->is_strict ? 'wrong' : $read->{saved_items} ? 'stops' : 'skipped',
            koha   => !$self->profile->is_strict ? "Koha keeps the first $max characters in $column, with no message."
            : $read->{saved_items} ? "The import stops at this record: $column holds $max characters."
            : "Koha loses the record and still shows it as imported: $column holds $max characters.",
            advice => 'Shorten the value in the file.',
            );
    }
    return @findings;
}

1;

__END__

=encoding utf8

=head1 NAME

Koha::Contrib::ImportCheck::Check::RecordValueTooLong - values of the record that do not fit, such as a long item type in 942

=head1 DESCRIPTION

Koha copies some values of a record to columns of their own, and a few of these are short. What happens depends on
C<strict_sql_modes>, as in L<Koha::Contrib::ImportCheck::Check::ValueTooLong>.

=head1 METHODS

=head2 code

=head2 title

=head2 record

=cut
