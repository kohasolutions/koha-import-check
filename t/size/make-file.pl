#!/usr/bin/perl

# Writes a large MARC file for the size test: make-file.pl FIRST LAST FILE [bad]
# Each record is about as long as a real one (some 900 bytes), with one or two items. With "bad" every item has problems.
use strict;
use warnings;
use utf8;

use MARC::Field;
use TestMarc qw( record );

my ( $first, $last, $path, $bad ) = @ARGV;
my @subjects = ( 'Libraries -- Automation', 'اردو ادب -- تاریخ', 'Cataloguing', 'Éducation -- Histoire' );
open my $out, '>:raw', $path or die "Cannot write $path: $!";
for my $n ( $first .. $last ) {
    my %wrong = $bad ? ( a => 'NONE', y => 'NONE', d => '31/12/2020', g => 'Rs 500', o => 'X' x 300 ) : ();
    my @items = map { { p => sprintf( '9%08d%d', $n, $_ ), o => "025.1 T$n", d => '2026-12-31', g => '12.50', %wrong } }
        1 .. 1 + $n % 2;
    my $record = record( "Title number $n: کتاب", @items );
    $record->insert_fields_ordered( MARC::Field->new( '001', "size$n" ),
        MARC::Field->new( '008', '261228s2026    xxu           000 0 eng d' ) );
    $record->insert_fields_ordered(
        MARC::Field->new( '100', '1',  q{ }, a => "Author $n, First" ),
        MARC::Field->new( '520', q{ }, q{ }, a => 'A summary of some length, as real records have. ' x 8 ),
        map { MARC::Field->new( '650', q{ }, '0', a => $_ ) } @subjects
    );
    my $bytes = $record->as_usmarc;
    utf8::encode($bytes) if utf8::is_utf8($bytes);
    print {$out} $bytes;
}
close $out or die "Cannot write $path: $!";
