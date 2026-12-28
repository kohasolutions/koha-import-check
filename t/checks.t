use strict;
use warnings;
use utf8;

use Test::More;
use TestMarc qw( file_of profile_data record );

use Koha::Contrib::ImportCheck;
use Koha::Contrib::ImportCheck::Profile;

sub found {
    my ( $over, @items ) = @_;
    my $profile = Koha::Contrib::ImportCheck::Profile->new( profile_data( %{$over} ) );
    my $file    = file_of( record( 'One', @items ) );
    my $report  = Koha::Contrib::ImportCheck->new( profile => $profile )->check_file("$file");
    return [ map { "$_->{code} $_->{column} $_->{effect}" } $report->findings ];
}
my $strict = { strict_sql_modes => 1 };

# What Koha 26.11 did with each of these: my-opac scripts/ks-marc-checker/last-proof.txt and the step 1 runs of this tool.
my @cases = (
    [ 'a good item', {}, { p => '1' }, [], [] ],
    [
        'an unknown home library', {},
        { a => 'NOPE' }, ['library-unknown homebranch stops'],
        ['library-unknown homebranch stops']
    ],
    [
        'an unknown current library', {},
        { b => 'NOPE' }, ['library-unknown holdingbranch stops'],
        ['library-unknown holdingbranch stops']
    ],
    [ 'small letters',             {}, { a => 'cpl', b => 'cpl' }, [], [] ],
    [ 'a space after the library', {}, { a => 'CPL ' },            [], [] ],
    [
        'a space before the library', {},
        { a => ' CPL' }, ['library-unknown homebranch stops'],
        ['library-unknown homebranch stops']
    ],
    [
        'two libraries in one item', {},
        { a => [ 'CPL', 'MPL' ] }, ['library-unknown homebranch stops'],
        ['library-unknown homebranch stops']
    ],
    [ 'the same library twice in one item',    {}, { a => [ 'CPL', 'CPL' ] }, [], [] ],
    [ 'a library 0, which Koha reads as none', {}, { a => '0' },              [], [] ],
    [
        'two barcodes in one item, joined with " | "', {},
        { p => [ '1' x 15, '2' x 15 ] }, ['value-too-long barcode wrong'],
        ['value-too-long barcode stops']
    ],
    [ 'no library',                 {}, { a => undef, b => undef }, [], [] ],
    [ 'a barcode of 32 characters', {}, { p => '1' x 32 },          [], [] ],
    [
        'a barcode of 33 characters', {},
        { p => '1' x 33 }, ['value-too-long barcode wrong'],
        ['value-too-long barcode stops']
    ],
    [ '32 characters and spaces around', {}, { p => q{  } . '1' x 32 . q{  } }, [], [] ],
    [ '32 letters of two bytes',         {}, { p => 'ك' x 32 },                 [], [] ],
    [
        'a call number of 256 characters', {},
        { o => 'x' x 256 }, ['value-too-long itemcallnumber wrong'],
        ['value-too-long itemcallnumber stops']
    ],
    [ 'spaces at the end do not count', {}, { o => 'x' x 255 . q{   } }, [], [] ],
    [ 'a column with no length',        {}, { d => 'x' x 500 },          [], [] ],
    [
        'a long code that is cut to a library', {},
        { a => 'CPL       XX' }, ['value-too-long homebranch wrong'],
        ['value-too-long homebranch stops']
    ],
);
for my $case (@cases) {
    my ( $name, $over, $item, $usual, $in_strict ) = @{$case};
    is_deeply found( $over,                    $item ), $usual,     $name;
    is_deeply found( { %{$over}, %{$strict} }, $item ), $in_strict, "$name, strict_sql_modes 1";
}

my $moved = profile_data;
$moved->{item_fields}{homebranch}{subfield} = 'z';
is_deeply found( { item_fields => $moved->{item_fields} }, { a => 'NOPE', z => 'CPL' } ), [],
    'the mapping of the profile is used, not a fixed 952 $a';

done_testing;
