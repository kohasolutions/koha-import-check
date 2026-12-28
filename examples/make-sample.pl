#!/usr/bin/perl

# Writes examples/books.mrc: five made-up records, with a problem in three of them.
use strict;
use warnings;
use utf8;

use TestMarc qw( record );

my @records = (
    record( 'A first book',  { p => '1001', o => '025.1 ABC' } ),
    record( 'A second book', { p => '1002-' . 'X' x 30 } ),
    record( 'اردو ادب',      { p => '1003', a => 'MAIN' }, { p => '1004', a => 'MAIN' } ),
    record( 'A fourth book', { p => '1005', a => 'cpl', b => 'main' } ),
);
open my $out, '>:raw', 'examples/books.mrc' or die "Cannot write the sample: $!";
for my $record (@records) {
    my $bytes = $record->as_usmarc;
    utf8::encode($bytes) if utf8::is_utf8($bytes);
    print {$out} $bytes;
}
print {$out} "not a MARC record\x1D";
close $out or die "Cannot write the sample: $!";
