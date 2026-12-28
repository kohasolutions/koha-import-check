package Koha::Contrib::ImportCheck::Util;

use strict;
use warnings;
use feature qw( fc );

use Exporter           qw( import );
use Unicode::Normalize qw( NFD );

our @EXPORT_OK = qw( cut db_key );

sub db_key {
    my ($value) = @_;
    $value = NFD($value);
    $value =~ s/\p{Mn}//g;
    $value =~ s/ +\z//;
    return fc $value;
}

sub cut {
    my ( $value, $max ) = @_;
    return defined $max ? substr( $value, 0, $max ) : $value;
}

1;

__END__

=encoding utf8

=head1 NAME

Koha::Contrib::ImportCheck::Util - text compared and cut as Koha's database does it

=head1 FUNCTIONS

=head2 db_key

    db_key('cpl ') eq db_key('CPL')

The value as Koha's columns compare it (C<utf8mb4_unicode_ci>): capital letters, accents and spaces at the end make no
difference.

=head2 cut

    cut( $value, 10 )

The first characters of the value, as many as the column holds.

=cut
