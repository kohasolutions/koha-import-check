package Koha::Contrib::ImportCheck::Check::Barcode;

use strict;
use warnings;

use parent qw( Koha::Contrib::ImportCheck::Check );

use Koha::Contrib::ImportCheck::Util qw( cut db_key );

sub code  { return 'barcode-exists' }
sub title { return 'A barcode that is in Koha already' }

sub prepare {
    my ( $self, @items ) = @_;
    my @barcodes = grep { defined } map { ( $_->{barcode}, $self->_saved( $_->{barcode} ) ) } @items;
    $self->{in_koha}{$_} = 1 for @barcodes ? $self->profile->existing_barcodes(@barcodes) : ();
    return;
}

# Koha looks for the barcode as it is in the file, and only then cleans it. The database cuts it.
sub _saved {
    my ( $self, $barcode ) = @_;
    return if !defined $barcode;
    return cut( $self->profile->clean_barcode($barcode), $self->profile->item_field('barcode')->{max_length} );
}

sub item {
    my ( $self, $item, $context ) = @_;
    my $barcode = $item->{barcode} // return;
    return ( $self->_joined($barcode), $self->_used( $barcode, $context ) );
}

sub _joined {
    my ( $self, $barcode ) = @_;
    return if $barcode !~ / [|] /;
    return $self->finding(
        'barcode', $barcode,
        code   => 'barcode-joined',
        title  => 'Two barcodes in one item',
        effect => 'wrong',
        koha   => 'Koha joins them into one barcode, with no message.',
        advice => 'Leave one barcode in each item.',
    );
}

sub _used {
    my ( $self, $barcode, $context ) = @_;
    my $before = $self->_where( db_key($barcode) );
    return $self->_found( $barcode, $before ) if $before;

    my $cleaned = $self->profile->clean_barcode($barcode);
    my $saved   = $self->_saved($barcode);
    my $is_cut  = db_key($cleaned) ne db_key($saved);
    my $clash   = $self->_where( db_key($saved) );
    $self->{in_file}{ db_key($saved) } //= $context->{number};
    return if !$clash;
    return if $is_cut && $self->profile->is_strict;    # it stops because it is too long
    return $self->finding(
        'barcode',
        $barcode,
        effect => 'stops',
        $is_cut
        ? (
            code  => 'barcode-clash-cut',
            title => 'A long barcode that becomes the same as another one',
            koha  => "Koha cuts it to \"$saved\", which is $clash, and the import stops at this record.",
            )
        : (
            code  => 'barcode-clash-cleaned',
            title => 'A barcode that becomes the same as another one',
            koha  => "Koha changes it to \"$saved\", which is $clash, and the import stops at this record.",
        ),
        advice => 'Correct the barcode in the file.',
    );
}

sub _where {
    my ( $self, $key ) = @_;
    return "in record $self->{in_file}{$key} of this file" if $self->{in_file}{$key};
    return 'in Koha already'                               if $self->{in_koha}{$key};
    return;
}

sub _found {
    my ( $self, $barcode, $before ) = @_;
    my $in_file = $before =~ /file/;
    return if $self->replace && !$in_file;
    return $self->finding(
        'barcode', $barcode,
        $in_file ? ( code => 'barcode-twice', title => 'The same barcode twice in the file' ) : (),
        effect => $self->replace ? 'wrong' : 'skipped',
        koha   => $self->replace
        ? "The barcode is $before. This item replaces that one."
        : "The barcode is $before. Koha leaves this item out and counts it as an error.",
        advice => 'Give the item its own barcode, or take it out of the file.',
    );
}

1;

__END__

=encoding utf8

=head1 NAME

Koha::Contrib::ImportCheck::Check::Barcode - barcodes that are used already

=head1 DESCRIPTION

Follows the order of the file, as the import does. Koha first looks for the barcode exactly as it is in the file: when it is
there, only this item is left out (C<barcode-exists>, C<barcode-twice>). Then it cleans the barcode and the database cuts it.
When the result is there, nothing catches it and the import stops (C<barcode-clash-cleaned>, C<barcode-clash-cut>).
C<barcode-joined> is an item with two barcodes.

=head1 METHODS

=head2 code

=head2 title

=head2 prepare

=head2 item

=cut
