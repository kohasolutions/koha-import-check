# Runs on a Koha server as the user of the site: make test-live. It only reads; the last tests prove it.
use strict;
use warnings;
use utf8;

use File::Temp qw();
use Test::More;

binmode $_, ':encoding(UTF-8)' for Test::More->builder->output, Test::More->builder->failure_output;

use Koha::Contrib::ImportCheck::Profile;
use Koha::Contrib::ImportCheck::Source::Koha;
use Koha::Contrib::ImportCheck::Util qw( db_key );

my $source = Koha::Contrib::ImportCheck::Source::Koha->new;
my $dbh    = C4::Context->dbh;
my $tables =
    'SELECT (SELECT COUNT(*) FROM items), (SELECT COUNT(*) FROM biblio), (SELECT COUNT(*) FROM import_batches), (SELECT COUNT(*) FROM action_logs)';
my $before  = join ',', $dbh->selectrow_array($tables);
my $data    = $source->profile_data;
my $profile = Koha::Contrib::ImportCheck::Profile->new( $data, $source );

is $profile->koha_version, Koha::version(), 'the version';
ok !exists $data->{barcodes}, 'no barcodes unless they are asked for';
for my $column (qw( homebranch holdingbranch barcode itype itemcallnumber location price itemlost dateaccessioned )) {
    my ( $tag, $subfield ) = C4::Biblio::GetMarcFromKohaField("items.$column");
    my $field = $profile->item_field($column);
    is "$field->{tag} $field->{subfield}", "$tag $subfield", "$column: the MARC subfield";
}
is $profile->item_field('itemcallnumber')->{max_length}, 255, 'a length';
is_deeply [ @{ $profile->item_field('itemlost') }{qw( type min max nullable )} ], [ 'integer', -128, 127, 0 ],
    'a whole number';
is_deeply [ @{ $profile->item_field('price') }{qw( type min max nullable )} ],
    [ 'decimal', '-999999.99', '999999.99', 1 ], 'a price';
is $profile->item_field('dateaccessioned')->{type}, 'date', 'a date';
my $file = File::Temp->new;
$profile->save("$file");
is_deeply( Koha::Contrib::ImportCheck::Profile->load("$file")->{data}, $data, 'saved and read again, the same' );

my @some =
    @{ $dbh->selectcol_arrayref('SELECT barcode FROM items WHERE barcode IS NOT NULL ORDER BY barcode LIMIT 1200') };
is_deeply [ sort $profile->existing_barcodes( @some, 'no such barcode' ) ], [ sort map { db_key($_) } @some ],
    'finds barcodes, in groups';
is_deeply [ $profile->existing_barcodes( lc("$some[0]") . q{  } ) ], [ db_key( $some[0] ) ], 'as the database compares';
is $profile->clean_barcode('  12 3 '), C4::Circulation::barcodedecode('  12 3 '), 'cleans a barcode as Koha does';

my @pairs = map { [ split /=/ ] }
    qw( À1=A1 ß=ss æ=ae ø=o Đ=D ł=l أ=ا ی=ي ک=ك ہ=ه ة=ه ۱۲=12 ١٢=12 ـA=A Ａ１=A1 A–1=A-1 😀=😁 😀=A ति=त ё=е й=и ї=і ½=1/2 );
push @pairs, [ "A\x{200C}B", 'AB' ], [ "A\x{A0}", 'A' ], [ "A\t", 'A' ], [ 'A 1', 'A1' ], [ "e\x{301}", 'é' ];
for my $pair (@pairs) {
    utf8::upgrade($_) for @{$pair};
    my ($same) =
        $dbh->selectrow_array( 'SELECT CONVERT(? USING utf8mb4) = CONVERT(? USING utf8mb4) COLLATE utf8mb4_unicode_ci',
        undef, @{$pair} );
    is db_key( $pair->[0] ) eq db_key( $pair->[1] ) ? 1 : 0, $same, "compares as the database: @{$pair}";
}

my $wrote = eval {
    local $SIG{__WARN__} = sub { };
    $dbh->do('DELETE FROM import_batches WHERE import_batch_id = -1');
    1;
} && !$dbh->err;
ok !$wrote, 'the database refuses to write in this session';
like $dbh->errstr, qr/READ ONLY/i, '... because it is read only';
is join( ',', $dbh->selectrow_array($tables) ), $before, 'no row was added or removed';

done_testing;
