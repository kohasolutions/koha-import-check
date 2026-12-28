use strict;
use warnings;
use utf8;

use File::Temp qw();
use Test::More;
use lib 't/lib';
use TestMarc qw( file_of record );

use Koha::Contrib::ImportCheck::Reader;

sub all_of {
    my ($file) = @_;
    my $reader = Koha::Contrib::ImportCheck::Reader->new("$file");
    my @read;
    while ( my $one = $reader->next ) { push @read, $one }
    return ( $reader->format, @read );
}
my $titles = sub {
    return [ map { $_->{record} ? $_->{record}->subfield( '245', 'a' ) : 'ERROR' } @_ ];
};

subtest 'ISO 2709' => sub {
    my ( $format, @read ) = all_of( file_of( record('One'), "\r\n", record('Café اردو'), "\n" ) );
    is $format, 'ISO 2709', 'the format';
    is_deeply $titles->(@read), [ 'One', 'Café اردو' ], 'every record, with its text, and no record for the line ends';
    is_deeply [ map { $_->{number} } @read ], [ 1, 2 ], 'numbered from 1';
};

subtest 'a record that does not say it is UTF-8' => sub {
    my $bytes = record('Café')->as_usmarc;
    utf8::encode($bytes) if utf8::is_utf8($bytes);
    substr $bytes, 9, 1, q{ };
    my ( undef, @read ) = all_of( file_of($bytes) );
    is_deeply $titles->(@read), ['Café'], 'is read as Koha reads it: by its bytes';
};

subtest 'a bad record does not end the run' => sub {
    my ( undef, @read ) = all_of( file_of( record('One'), "ABCDE is not a length\x1D", "short\x1D", record('Two') ) );
    is_deeply $titles->(@read), [ 'One', 'ERROR', 'ERROR', 'Two' ], 'the records around it are read';
    like $read[1]{error},   qr/length/i,  'and it says why';
    unlike $read[1]{error}, qr/ line \d/, 'without a line of our code';
};

subtest 'an empty file' => sub {
    my ( undef, @read ) = all_of( file_of(q{}) );
    is scalar @read, 0, 'has no records';
};

subtest 'MARCXML' => sub {
    my $record =
        '<record><leader>00000nam  2200000 i 4500</leader><datafield tag="245" ind1="1" ind2="0"><subfield code="a">%s</subfield></datafield></record>';
    my $xml = sub {
        return
              '<?xml version="1.0" encoding="UTF-8"?><collection xmlns="http://www.loc.gov/MARC21/slim">'
            . join( q{}, @_ )
            . '</collection>';
    };
    my $good = $xml->(
        sprintf( $record,               'One' ),
        sprintf( $record =~ s/245/24/r, 'Bad tag' ),
        sprintf( $record,               'اردو &amp; more' )
    );
    my ( $format, @read ) = all_of( file_of($good) );
    is $format, 'MARCXML', 'the format';
    is_deeply $titles->(@read), [ 'One', 'ERROR', 'اردو & more' ], 'a bad record does not end the run';
    is $read[1]{koha}, 'repeats', 'and it says what Koha does';
    my @three = map { sprintf $record, $_ } 'One', 'A & B', 'Three';
    ( undef, @read ) = all_of( file_of( $xml->(@three) ) );
    is_deeply $titles->(@read), [ 'One', 'ERROR', 'Three' ], 'nor does an error in the XML';
    ( undef, @read ) = all_of( file_of( $xml->( @three[ 1, 2 ] ) ) );
    is_deeply [ map { $_->{koha} } @read ], ['ends'], 'a bad first record ends it, as in Koha';
    ( undef, @read ) = all_of( file_of( substr $xml->( @three[ 0, 2 ] ), 0, -30 ) );
    is_deeply [ map { $_->{koha} // 'read' } @read ], [ 'read', 'ends' ], 'a file that was cut off';
    my $secret = File::Temp->new;
    print {$secret} 'SECRET';
    close $secret or die $!;
    ( undef, @read ) = all_of(
        file_of(
                  qq{<!DOCTYPE r [<!ENTITY x SYSTEM "file://$secret">]><collection>}
                . sprintf( $record, 'x&x;' )
                . '</collection>'
        )
    );
    unlike join( q{}, @{ $titles->(@read) } ), qr/SECRET/, 'a file cannot make the reader open another file';
};

subtest 'MARCXML that is not marked as UTF-8' => sub {
    for my $case ( [ q{ }, 'اردو', 1 ], [ 'a', 'اردو', 0 ], [ q{ }, 'Tea', 0 ] ) {
        my ( $flag, $title, $lost ) = @{$case};
        my ( undef, $read ) = all_of(
            file_of(
                qq{<collection><record><leader>00000nam ${flag}2200000 i 4500</leader><datafield tag="245" ind1="1" ind2="0"><subfield code="a">$title</subfield></datafield></record></collection>}
            )
        );
        is_deeply $read->{notes}, [ $lost ? { code => 'encoding-lost' } : () ],
            "leader/09 \"$flag\", " . ( $title eq 'Tea' ? 'plain' : 'Urdu' );
    }
};

ok !eval { Koha::Contrib::ImportCheck::Reader->new('/no/such/file'); 1 }, 'a missing file dies';
like $@, qr/Cannot open/, 'and says so';

done_testing;
