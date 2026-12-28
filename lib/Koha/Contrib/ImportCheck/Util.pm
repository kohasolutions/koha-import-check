package Koha::Contrib::ImportCheck::Util;

use strict;
use warnings;
use utf8;

use Exporter qw( import );
use Unicode::Collate;

our @EXPORT_OK = qw( cut db_key );

my $COLLATE = Unicode::Collate->new( level => 1, variable => 'non-ignorable', normalization => 'NFD' );

# Letters that Koha's database keeps apart and newer Unicode rules join with another letter. Each pair gets a code of its own.
my $APART = 'ĐđŁłØøĦħĿŀÐðÆæЃѓЇїЌќЎўـ';
my %CODE  = map { substr( $APART, $_, 1 ) => chr( 0xE000 + int( $_ / 2 ) ) } 0 .. length($APART) - 1;

# The key of a text is the weights of its letters, then a mark that is the same for every text.
my $END    = $COLLATE->getSortKey(q{});
my %KEY_OF = map { my $key = $COLLATE->getSortKey($_); ( $_ => substr $key, 0, length($key) - length $END ) }
    map { chr } 0x20 .. 0x7E;

sub db_key {
    my ($value) = @_;
    $value =~ s/[ \x{A0}\x{2000}-\x{200A}\x{202F}\x{205F}\x{3000}]+\z//;    # spaces of every kind
    if ( $value =~ /[^\x00-\x7F]/ ) {
        $value =~ s/([$APART])/$CODE{$1}/g;
        $value =~ s/[^\x{0}-\x{FFFF}]/\x{FFFD}/g;   # the database takes all of these, emoji too, for the same character
    }
    elsif ( $value !~ /[^\x20-\x7E]/ ) {

# Most values are plain letters and digits. Their key is the keys of the letters one after the other: many times faster.
        return join( q{}, @KEY_OF{ split //, $value } ) . $END;
    }
    return $COLLATE->getSortKey($value);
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

A key that is the same for two values when Koha's columns (C<utf8mb4_unicode_ci>) take them for the same: capital letters,
accents, spaces at the end and the kind of digits make no difference. For comparing only, not for reading.

=head2 cut

    cut( $value, 10 )

The first characters of the value, as many as the column holds.

=cut
