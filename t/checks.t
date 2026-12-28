use strict;
use warnings;
use utf8;

use MARC::Field;
use Test::More;
use lib 't/lib';
use TestMarc qw( file_of profile_data record );

use Koha::Contrib::ImportCheck;
use Koha::Contrib::ImportCheck::Profile;

sub check {
    my ( $over, $items, @parts ) = @_;
    my $profile = Koha::Contrib::ImportCheck::Profile->new( profile_data( %{$over} ) );
    my $file    = file_of(@parts);
    my $report  = Koha::Contrib::ImportCheck->new( profile => $profile, items => $items )->check_file("$file");
    return [ map { join q{ }, $_->{record}, $_->{code}, $_->{column} // (), $_->{effect} } $report->findings ];
}

# One item. What is expected without the record number; "wrong/stops" is: wrong, and stops when strict_sql_modes is 1.
sub item_is {
    my ( $name, $item, @expected ) = @_;
    for my $strict ( 0, 1 ) {
        my @want =
            map { my $line = "1 $_"; $strict ? $line =~ s{ wrong/stops}{ stops}r : $line =~ s{/stops}{}r } @expected;
        is_deeply check( { strict_sql_modes => $strict }, 'add', record( 'One', $item ) ), \@want,
            "$name, strict_sql_modes $strict";
    }
    return;
}

# What Koha 26.11 did with these: my-opac scripts/ks-marc-checker/last-proof.txt and the step 1 runs of this tool.
item_is( 'a good item', { p => '1', c => 'CART', 8 => 'FIC', d => '2020-12-31', g => '12.50', 7 => '-1', 1 => '0' } );

item_is( 'an unknown home library',               { a => 'NOPE' },           'library-unknown homebranch stops' );
item_is( 'an unknown current library',            { b => 'NOPE' },           'library-unknown holdingbranch stops' );
item_is( 'a space before the library',            { a => ' CPL' },           'library-unknown homebranch stops' );
item_is( 'two libraries in one item',             { a => [ 'CPL', 'MPL' ] }, 'library-unknown homebranch stops' );
item_is( 'the same library twice in one item',    { a => [ 'CPL', 'CPL' ] } );
item_is( 'small letters and a space after',       { a => 'cpl ', b => 'cpl' } );
item_is( 'no home library',                       { a => undef },          'library-missing homebranch wrong' );
item_is( 'no current library',                    { b => q{} },            'library-missing holdingbranch wrong' );
item_is( 'a library 0, which Koha reads as none', { a => '0' },            'library-missing homebranch wrong' );
item_is( 'a long code that is cut to a library',  { a => 'CPL       XX' }, 'value-too-long homebranch wrong/stops' );

item_is( 'a barcode of 32 characters',         { p => '1' x 32 } );
item_is( 'a barcode of 33 characters',         { p => '1' x 33 }, 'value-too-long barcode wrong/stops' );
item_is( '32 characters and spaces around',    { p => q{  } . '1' x 32 . q{  } } );
item_is( '32 letters of two bytes',            { p => 'ك' x 32 } );
item_is( 'a control character does not count', { p => "\x07" . '1' x 32 } );
item_is(
    'two barcodes in one item, joined with " | "',
    { p => [ '1' x 15, '2' x 15 ] },
    'barcode-joined barcode wrong',
    'value-too-long barcode wrong/stops'
);
item_is( 'a call number of 256 characters', { o => 'x' x 256 }, 'value-too-long itemcallnumber wrong/stops' );
item_is( 'spaces at the end do not count',  { o => 'x' x 255 . q{   } } );
item_is( 'a long note',                     { z => 'x' x 9000 } );
item_is( 'a long sorting form',             { 6 => 'x' x 256 }, 'value-too-long cn_sort wrong/stops' );
item_is( 'a long sorting form that Koha writes again', { 6 => 'x' x 256, o => '025' } );

item_is( 'an unknown item type', { y => 'NOPE' }, 'itemtype-unknown itype wrong' );
item_is( 'no item type',         { y => undef },  'itemtype-missing itype wrong' );
item_is( 'an item type in small letters', { y => 'bk' } );

item_is( 'a location that is not listed',        { c => 'ROOF' }, 'value-not-authorised location wrong' );
item_is( 'a collection that is not listed',      { 8 => 'ROOF' }, 'value-not-authorised ccode wrong' );
item_is( 'a lost status that is not listed',     { 1 => '99' },   'value-not-authorised itemlost wrong' );
item_is( 'a negative status that is not listed', { 7 => '-2' },   'value-not-authorised notforloan wrong' );
item_is( 'a status written 01',                  { 1 => '01' } );
item_is( 'a list with no values is not used',    { j => '7' } );

item_is( "the date $_", { d => $_ } ) for '2020-12-31', '20201231', '2020/1/5', '2020-12-31 10:00:00', '2024-02-29';
item_is( "the date $_", { d => $_ }, 'date-unreadable dateaccessioned wrong/stops' )
    for '31/12/2020', '2020', '2020-12', '2020--12-31', '2020 12 31', '2020-12-311', '2020-13-01', '2023-02-29',
    'May 2020', '0000-00-00';
item_is( "the date $_", { d => $_ } ) for '2020.1.5', '2020-12-31T10:00:00', '2020-12-31.', '20201231100000';
item_is( "the date $_", { d => $_ }, 'date-short-year dateaccessioned wrong' )
    for '31/12/20', '1/2/20', '20-12-31', '201231';
is_deeply check( { strict_sql_modes => $_->[0] }, 'add', record( 'One', { d => '2020-12-31x' } ) ), $_->[1],
    "letters after a date, strict_sql_modes $_->[0]"
    for [ 0, [] ], [ 1, ['1 date-unreadable dateaccessioned stops'] ];
item_is( 'a due date, which Koha takes out', { q => 'nonsense' } );

item_is( "the price $_", { g => $_ } ) for '500', '12.5', '.5', '999999.99', '-3';
item_is( "the price $_", { g => $_ }, 'number-unreadable price wrong' )       for 'Rs 500', '1,250.00';
item_is( "the price $_", { g => $_ }, 'number-unreadable price wrong/stops' ) for 'Inf',    'NaN';
item_is( 'a price that is too big', { v => $_ }, 'number-too-big replacementprice wrong/stops' )
    for '1000000', '999999.995';
item_is( 'text for not for loan', { 7 => 'yes' },   'number-unreadable notforloan wrong' );
item_is( 'too many checkouts',    { l => '40000' }, 'number-too-big issues wrong/stops' );
item_is( 'the most checkouts',    { l => '32767' } );

subtest 'what is saved in place of a bad number' => sub {
    my $profile = Koha::Contrib::ImportCheck::Profile->new(profile_data);
    my $koha    = sub {
        my $file = file_of( record( 'One', {@_} ) );
        return join q{ },
            map { $_->{koha} } Koha::Contrib::ImportCheck->new( profile => $profile )->check_file("$file")->findings;
    };
    like $koha->( 7 => 'yes' ),     qr/saves 0 in notforloan/,     'a status: 0';
    like $koha->( g => 'x' ),       qr/leaves price empty/,        'a price: empty';
    like $koha->( g => '1000000' ), qr/saves 999999\.99 in price/, 'too big: the largest';
    like $koha->( l => '-40000' ),  qr/saves -32768 in issues/,    'too small: the smallest';
};

subtest 'the item type of the record' => sub {
    my $with = sub {
        my ( $types, $item ) = @_;
        my $record = record( 'One', $item );
        $record->append_fields( map { MARC::Field->new( '942', q{ }, q{ }, c => $_ ) } @{$types} );
        return check( {}, 'add', $record );
    };
    is_deeply $with->( ['BK'],   { y => undef } ), [],                                 'is used when the item has none';
    is_deeply $with->( ['NOPE'], { y => undef } ), ['1 itemtype-unknown itype wrong'], 'and is checked';
    is_deeply $with->( [ 'BK', 'CF' ], { y => undef } ), ['1 itemtype-unknown itype wrong'], 'two are joined into one';
    is_deeply $with->( ['NOPE'],       { y => 'BK' } ),  [], 'the type of the item comes first';
};

subtest 'a long value in 942' => sub {
    my $with = sub {
        my ( $strict, $length, @items ) = @_;
        my $record = record( 'One', @items );
        $record->append_fields( MARC::Field->new( '942', q{ }, q{ }, h => 'x' x $length ) );
        return check( { strict_sql_modes => $strict }, 'add', $record );
    };
    is_deeply $with->( 0, 30, {} ), [],                                'as long as it may be';
    is_deeply $with->( 0, 31, {} ), ['1 record-value-too-long wrong'], 'cut';
    is_deeply $with->( 1, 31, {} ), ['1 record-value-too-long stops'], 'strict, with items: stops';
    is_deeply $with->( 1, 31 ), ['1 record-value-too-long skipped'], 'strict, without items: lost';
};

subtest 'barcodes' => sub {
    my $barcodes = sub {
        my ( $over, @codes ) = @_;
        my $strict = delete $over->{strict};
        my $items  = delete $over->{items} // 'add';
        return check( { barcodes => [ 'OLD1', 'Z' x 32 ], strict_sql_modes => $strict // 0, %{$over} },
            $items, map { record( "Book $_", { p => $_ } ) } @codes );
    };
    is_deeply $barcodes->( {}, 'A1', 'A2' ), [], 'two that differ';
    is_deeply $barcodes->( {}, 'old1 ' ), ['1 barcode-exists barcode skipped'],
        'one that is in Koha, as the database compares';
    is_deeply $barcodes->( {}, ' OLD1' ), ['1 barcode-clash-cleaned barcode stops'], 'the same with a space before it';
    is_deeply check( { barcodes => ['OLD1'] }, 'add', record( 'One', { p => 'OLD1', a => 'NOPE', d => 'x' } ) ),
        ['1 barcode-exists barcode skipped'], 'an item that is left out has no other problem';
    is_deeply $barcodes->( {}, 'A1', 'a1' ), ['2 barcode-twice barcode skipped'], 'twice in the file';
    is_deeply $barcodes->( {}, "A\x{6F1}", 'a1' ), ['2 barcode-twice barcode skipped'],
        'Urdu digits are the same as others';
    is_deeply $barcodes->( {}, 'Đ1', 'D1', 'Ø1', 'O1' ), [], 'letters that the database keeps apart';
    is_deeply $barcodes->( {}, "\x{1F600}", "\x{1F601}" ), ['2 barcode-twice barcode skipped'],
        'two emoji are the same';
    is_deeply $barcodes->( {}, 'A1', ' A1' ), ['2 barcode-clash-cleaned barcode stops'],
        'twice, once with a space before it';
    is_deeply $barcodes->( {}, ' A1', 'A1' ), ['2 barcode-twice barcode skipped'], 'the other way round: found';
    my ( $long, $other ) = map { 'L' x 32 . $_ } 1, 2;
    is_deeply $barcodes->( {}, $long, $other ),
        [ '1 value-too-long barcode wrong', '2 barcode-clash-cut barcode stops', '2 value-too-long barcode wrong' ],
        'two long ones with the same start';
    is_deeply $barcodes->( {}, $long, 'L' x 32 ),
        [ '1 value-too-long barcode wrong', '2 barcode-twice barcode skipped' ],
        'a long one, then its first 32 characters: found';
    is_deeply $barcodes->( {}, 'Z' x 33 ), [ '1 barcode-clash-cut barcode stops', '1 value-too-long barcode wrong' ],
        'a long one that is cut to one in Koha';
    is_deeply $barcodes->( { strict => 1 }, $long, $other ), [ map { "$_ value-too-long barcode stops" } 1, 2 ],
        'strict_sql_modes 1: too long, and only that';
    is_deeply $barcodes->( { barcode_filter => 'whitespace' }, 'A 1', 'A1' ), ['2 barcode-twice barcode skipped'],
        'the white space filter';
    is_deeply $barcodes->( { items => 'replace' }, 'OLD1', 'A1', 'A1' ), ['3 barcode-twice barcode wrong'],
        'replace: one in Koha is fine, one twice in the file replaces the first';
    is_deeply $barcodes->( {}, ( map { "N$_" } 1 .. 450 ), 'OLD1', 'N3' ),
        [ '451 barcode-exists barcode skipped', '452 barcode-twice barcode skipped' ], 'far apart in a long file';
};

subtest 'records' => sub {
    is_deeply check( {}, 'add', record(' ') ),    ['1 title-missing wrong'], 'a title with nothing in it';
    is_deeply check( {}, 'add', record('Café') ), [],                        'UTF-8 that says so';
    my $text =
        sub { my $bytes = record(shift)->as_usmarc; utf8::encode($bytes) if utf8::is_utf8($bytes); return $bytes };
    my $flag = $text->('Café اردو');
    substr $flag, 9, 1, q{ };
    is_deeply check( {}, 'add', $flag ), ['1 encoding-flag note'], 'UTF-8 that does not say so';
    my $plain = $text->('Cafe');
    substr $plain, 9, 1, q{ };
    is_deeply check( {}, 'add', $plain ), [], 'plain English that does not say so';
    ( my $latin = $text->('CafX') ) =~ s/CafX/Caf\xE9/;
    is_deeply check( {}, 'add', $latin ), ['1 encoding-other wrong'], 'text that is not UTF-8';
    my $xml = sub {
        my $fields = join q{}, map {
            qq{<datafield tag="$_->[0]" ind1=" " ind2=" "><subfield code="$_->[1]">$_->[2]</subfield></datafield>}
        } @_;
        return check( {}, 'add',
            "<collection><record><leader>00000nam  2200000 i 4500</leader>$fields</record></collection>" );
    };
    is_deeply $xml->( [ 245, 'a', 'اردو' ] ), ['1 encoding-lost wrong'], 'MARCXML that does not say it is UTF-8';
    is_deeply [ grep { /encoding/ } @{ $xml->( [ 245, 'a', 'Tea' ], [ 952, 'o', 'اردو' ] ) } ], [],
        'only the text of an item: kept';
    my $whole = $text->('A long title');
    is_deeply check( {}, 'add', substr( $whole, 0, -6 ) . "\x1D" ), ['1 record-damaged wrong'], 'a record cut short';
    ( my $length = $whole ) =~ s/\A\d{5}/00999/;
    is_deeply check( {}, 'add', $length ), [], 'a wrong record length harms nothing';
};

subtest 'the mapping of the profile is used, not a fixed 952 $a' => sub {
    my $fields = profile_data->{item_fields};
    $fields->{homebranch}{subfield} = 'k';
    is_deeply check( { item_fields => $fields }, 'add', record( 'One', { a => 'NOPE', k => 'CPL' } ) ), [],
        'another subfield';
    delete $fields->{homebranch};
    is_deeply check( { item_fields => $fields }, 'add', record( 'One', { a => 'NOPE' } ) ), [],
        'a column with no subfield';
};

done_testing;
