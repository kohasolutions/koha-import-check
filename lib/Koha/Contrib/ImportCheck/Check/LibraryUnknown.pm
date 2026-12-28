package Koha::Contrib::ImportCheck::Check::LibraryUnknown;

use strict;
use warnings;

use parent qw( Koha::Contrib::ImportCheck::Check );

use Koha::Contrib::ImportCheck::Util qw( cut );

sub code  { return 'library-unknown' }
sub title { return 'A library code that is not in this Koha' }

sub item {
    my ( $self, $item ) = @_;
    my @findings;
    for my $column (qw( homebranch holdingbranch )) {
        my $code = $item->{$column} // next;

        # A code that is too long is cut before the database looks for the library.
        next if $self->profile->has_library( cut( $code, $self->profile->item_field($column)->{max_length} ) );
        push @findings,
            $self->finding(
            $column, $code,
            effect => 'stops',
            koha   => 'The import stops at this record. The records before it stay in the catalogue.',
            advice => 'Add the library in Koha (Administration, then Libraries), or correct the code in the file.',
            );
    }
    return @findings;
}

1;

__END__

=encoding utf8

=head1 NAME

Koha::Contrib::ImportCheck::Check::LibraryUnknown - home and current library codes that Koha does not have

=head1 DESCRIPTION

Koha does not look at the code before it saves the item, so the database refuses the item and the import ends there.
Capital letters and spaces at the end make no difference; a space at the start does.

=head1 METHODS

=head2 code

=head2 title

=head2 item

=cut
