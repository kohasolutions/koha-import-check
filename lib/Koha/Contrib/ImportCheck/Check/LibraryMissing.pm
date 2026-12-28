package Koha::Contrib::ImportCheck::Check::LibraryMissing;

use strict;
use warnings;

use parent qw( Koha::Contrib::ImportCheck::Check );

sub code  { return 'library-missing' }
sub title { return 'An item without a library' }

sub item {
    my ( $self, $item ) = @_;
    return map {
        $self->finding(
            $_, undef,
            effect => 'wrong',
            koha   => 'Koha saves the item with no '
                . ( $_ eq 'homebranch' ? 'home' : 'current' )
                . ' library, with no message.',
            advice => 'Put the library code in this subfield of every item.',
        )
        }
        grep { $self->profile->item_field($_) && !defined $item->{$_} } qw( homebranch holdingbranch );
}

1;

__END__

=encoding utf8

=head1 NAME

Koha::Contrib::ImportCheck::Check::LibraryMissing - items without a home or current library

=head1 DESCRIPTION

Koha accepts such an item and says nothing.

=head1 METHODS

=head2 code

=head2 title

=head2 item

=cut
