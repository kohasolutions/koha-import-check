package Koha::Contrib::ImportCheck::Check::ItemType;

use strict;
use warnings;

use parent qw( Koha::Contrib::ImportCheck::Check );

use Koha::Contrib::ImportCheck::Util qw( cut );

sub code  { return 'itemtype-unknown' }
sub title { return 'An item type that is not in this Koha' }

sub item {
    my ( $self, $item, $context ) = @_;
    my $own   = $item->{itype};
    my $type  = $own // $context->{record_item_type};
    my $from  = defined $own ? undef                                           : $self->profile->record_item_type;
    my @where = $from        ? ( field => "$from->{tag} \$$from->{subfield}" ) : ();
    my $field = $self->profile->item_field('itype') or return;
    if ( !defined $type ) {
        return $self->finding(
            'itype', undef,
            code   => 'itemtype-missing',
            title  => 'An item without an item type',
            effect => 'wrong',
            koha   => 'Koha saves the item with no item type, with no message. Circulation rules need one.',
            advice => 'Put the item type in this subfield of every item.',
        );
    }
    return if $self->profile->has_item_type( cut( $type, $field->{max_length} ) );
    return $self->finding(
        'itype', $type, @where,
        effect => 'wrong',
        koha   => 'Koha saves the item with a type that does not exist, with no message.',
        advice => 'Add the item type in Koha (Administration, then Item types), or correct the code in the file.',
    );
}

1;

__END__

=encoding utf8

=head1 NAME

Koha::Contrib::ImportCheck::Check::ItemType - item types that are missing or that Koha does not have

=head1 DESCRIPTION

An item with no type of its own gets the type of its record, usually 942 $c. Gives C<itemtype-unknown> and
C<itemtype-missing>.

=head1 METHODS

=head2 code

=head2 title

=head2 item

=cut
