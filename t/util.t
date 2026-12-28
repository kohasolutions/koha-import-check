use strict;
use warnings;
use utf8;

use Test::More;
use Unicode::Collate;

use Koha::Contrib::ImportCheck::Util qw( cut db_key );

# Plain text has a faster way to its key, which must be the key that the full rules give.
my $collate = Unicode::Collate->new( level => 1, variable => 'non-ignorable', normalization => 'NFD' );
my @plain   = map { chr } 0x20 .. 0x7E;
my @texts   = (
    q{}, 'CPL',
    '025.1 ABC',
    @plain,
    map {
        my $x = $_;
        map { "x$x$_" } @plain
    } @plain
);
srand 7;
push @texts, map {
    join q{},
        map { $plain[ rand @plain ] }
        1 .. 40
} 1 .. 2000;
s/ +\z// for my @kept = @texts;
is scalar( grep { db_key( $texts[$_] ) ne $collate->getSortKey( $kept[$_] ) } 0 .. $#texts ), 0,
    scalar(@texts) . ' plain texts have the key of the full rules';

is db_key('cpl '),  db_key('CPL'),  'capital letters and spaces at the end make no difference';
is db_key('Cafe'),  db_key('café'), 'nor do accents, one of the two being plain text';
is db_key('123'),   db_key('۱۲۳'),  'nor does the kind of digits';
isnt db_key('A-1'), db_key('A1'),   'a hyphen does';
isnt db_key(' 1'),  db_key('1'),    'and a space at the start';

is cut( 'اردو', 2 ),     'ار',   'cut by letters, not bytes';
is cut( 'اردو', undef ), 'اردو', 'no length, no cut';

done_testing;
