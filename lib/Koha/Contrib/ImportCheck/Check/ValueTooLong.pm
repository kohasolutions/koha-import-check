package Koha::Contrib::ImportCheck::Check::ValueTooLong;

use strict;
use warnings;

use parent qw( Koha::Contrib::ImportCheck::Check );

sub code  { return 'value-too-long' }
sub title { return 'A value longer than Koha can hold' }

sub item {
    my ( $self, $item ) = @_;
    my @findings;
    for my $column ( sort keys %{$item} ) {
        my $max = $self->profile->item_field($column)->{max_length} // next;

        # Koha works out the sorting form itself when there is a call number or a classification source.
        next if $column eq 'cn_sort' && ( defined $item->{itemcallnumber} || defined $item->{cn_source} );
        my $value = $item->{$column};
        $value = $self->profile->clean_barcode($value) if $column eq 'barcode';
        ( my $counted = $value ) =~ s/ +\z//;    # the database drops spaces at the end without a word
        my $length = length $counted;
        next if $length <= $max;
        push @findings,
            $self->finding(
            $column, $value,
            effect => $self->profile->is_strict ? 'stops' : 'wrong',
            koha   => $self->profile->is_strict
            ? "The import stops at this record: $column holds $max characters and this has $length."
            : "Koha keeps the first $max of $length characters of $column, with no message.",
            advice => 'Shorten the value in the file.',
            );
    }
    return @findings;
}

1;

__END__

=encoding utf8

=head1 NAME

Koha::Contrib::ImportCheck::Check::ValueTooLong - item values that do not fit their column

=head1 DESCRIPTION

What Koha does depends on C<strict_sql_modes> in F<koha-conf.xml>. With 0, the default of a Koha package, the value is cut
and nothing says so. With 1 the import stops.

=head1 METHODS

=head2 code

=head2 title

=head2 item

=cut
