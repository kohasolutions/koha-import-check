use strict;
use warnings;
use utf8;

use JSON::PP qw();
use Test::More;
use lib 't/lib';
use TestMarc qw( file_of profile_data record );
use Text::CSV;

use Koha::Contrib::ImportCheck;
use Koha::Contrib::ImportCheck::Profile;

my $checker = Koha::Contrib::ImportCheck->new( profile => Koha::Contrib::ImportCheck::Profile->new(profile_data) );
my $report  = sub { my $file = file_of(@_); return $checker->check_file("$file") };

my $clean = $report->( record( 'One', { p => '1' } ) );
is $clean->exit_code, 0, 'nothing found: 0';
like $clean->as_text, qr/1 record, 1 item\.\nNo problems found\./, 'and the text says so';

my $wrong = $report->( record( 'One', { p => '1' x 40 } ) );
is $wrong->exit_code, 1, 'wrong data: 1';
unlike $wrong->as_text, qr/would stop|No problems/, 'the text does not say that the import stops';

is $report->("not a record\x1D")->exit_code, 2, 'a record left out: 2';

my $stops = $report->( record('Good'), ( map { record( "Book $_", { a => 'NOPE' }, { a => 'nope' } ) } 1 .. 7 ) );
is $stops->exit_code,  2, 'an import that stops: 2';
is $stops->first_stop, 2, 'the first record that stops it';
like $stops->as_text, qr/would stop at record 2\./, 'is in the text';
is scalar( () = $stops->as_text =~ /"NOPE"/g ), 1, 'one code is one entry';
like $stops->as_text, qr/records 2, 3, 4, 5, 6 and 2 more \(14 times\)/, 'with its records and count';

my $data = JSON::PP->new->decode( $stops->as_json );
is scalar @{ $data->{findings} },         14,       'JSON has every finding';
is $data->{findings}[0]{title_of_record}, 'Book 1', 'with the title of the record';

is $data->{findings}[0]{item}, 1, 'and the number of the item';
is_deeply $data->{findings}, [ $stops->findings ], 'the same as in Perl';
like $stops->as_json, qr/"record":2,/, 'numbers are numbers';
is_deeply(
    JSON::PP->new->decode( $clean->as_json ),
    {
        file      => $clean->{file},
        format    => 'ISO 2709',
        records   => 1,
        items     => 1,
        stops_at  => undef,
        exit_code => 0,
        limits    => $clean->{limits},
        findings  => []
    },
    'JSON of a clean file'
);
my @pieces;
$stops->write_to( 'csv', sub { push @pieces, $_[0] } );
is scalar @pieces,       15,             'CSV is given one row at a time';
is join( q{}, @pieces ), $stops->as_csv, 'which together are the whole';
ok !eval { $clean->add( { effect => 'note', colour => 'red' } ); 1 }, 'a finding with an unknown key is refused';

my $odd = $report->( record( 'اردو, "x"', { a => '=1+1' } ) );
open my $in, '<:encoding(UTF-8)', \(
    my $bytes = do { my $t = $odd->as_csv; utf8::encode($t); $t }
) or die $!;
my $rows = Text::CSV->new( { binary => 1 } )->getline_all($in);
is $rows->[1][4], 'اردو, "x"', 'CSV keeps commas, quotes and Urdu';
is $rows->[1][6], q{'=1+1},    'and a formula is written as text';
unlike $report->( record( 'One', { a => "\e[2J" } ) )->as_text, qr/\e/, 'control characters do not reach the terminal';

my $marc  = '<record><leader>00000nam  2200000 i 4500</leader><controlfield tag="%s">1</controlfield></record>';
my $twice = $report->( '<collection>' . sprintf( $marc, '001' ) . sprintf( $marc, '1' ) . '</collection>' );
like $twice->as_text, qr/in record 2\n +Koha: +Koha imports the record before it a second time/, 'a bad MARCXML record';
is $twice->exit_code, 2, 'is a record that is lost: 2';

my $many = $report->( map { record( "Book $_", { y => "T$_" } ) } 1 .. 25 )->as_text;
is scalar( () = $many =~ /"T\d+" in record/g ), 20, 'one problem shows 20 values';
is scalar( () = $many =~ /To do:/g ),           1,  'and explains it once';
like $many, qr/ 5 more values; --format csv lists them all/,      'and says how many more there are';
like $many, qr/NOT CHECKED\n  Barcodes that are in Koha already/, 'the text says what was not checked';

like $report->( record( 'One', { p => '1' } ) )->as_text, qr/NOT CHECKED/,
    'and says it for every file, not only the first';

done_testing;
