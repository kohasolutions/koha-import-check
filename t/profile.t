use strict;
use warnings;
use utf8;

use Test::More;
use lib 't/lib';
use TestMarc qw( profile_data );

use Koha::Contrib::ImportCheck::Profile;

my $class   = 'Koha::Contrib::ImportCheck::Profile';
my $profile = $class->new( profile_data( libraries => [ 'CPL', 'Été' ] ) );

ok $profile->has_library($_),  "has the library \"$_\"" for 'CPL',  'cpl', 'CPL  ', 'ete';
ok !$profile->has_library($_), "has no library \"$_\""  for ' CPL', 'CP',  'CPLX',  q{};
is $profile->item_tag,  '952', 'the item field';
is $profile->is_strict, 0,     'not strict';

my %wrong = (
    'another format' => [ { format      => 2 },         qr/format 2/ ],
    'UNIMARC'        => [ { marcflavour => 'UNIMARC' }, qr/Only MARC21/ ],
    'no libraries'   => [ { libraries   => [] },        qr/no libraries/ ],
    'no item types'  => [ { item_types  => [] },        qr/no item types/ ],
    'a bad type'     =>
        [ { item_fields => { price => { tag => '952', subfield => 'g', type => 'money' } } }, qr/type of price/ ],
    'a number with no size' =>
        [ { item_fields => { price => { tag => '952', subfield => 'g', type => 'decimal' } } }, qr/how big price/ ],
    'barcodes that are no list' => [ { barcodes    => 'x' }, qr/barcodes/ ],
    'no item fields'            => [ { item_fields => {} },  qr/no item fields/ ],
    'a bad subfield' => [ { item_fields => { barcode => { tag => '952', subfield => 'p p' } } }, qr/fills barcode/ ],
    'a bad length'   => [
        { item_fields => { barcode => { tag => '952', subfield => 'p', max_length => 'x' } } },
        qr/length of barcode/
    ],
    'two item tags' => [
        { item_fields => { barcode => { tag => '952', subfield => 'p' }, itype => { tag => '995', subfield => 'r' } } },
        qr/952, 995/
    ],
);

for my $name ( sort keys %wrong ) {
    my ( $over, $message ) = @{ $wrong{$name} };
    ok !eval { $class->new( profile_data( %{$over} ) ); 1 }, "$name is refused";
    like $@, $message, '... with the reason';
}
is $class->load('examples/library.json')->koha_version, '26.11.00.000', 'the example file is a good profile';
ok !eval { $class->load('examples/make-sample.pl'); 1 }, 'a file that is not JSON is refused';

my $limits = sub { return join q{ }, $class->new( profile_data(@_) )->limits };
like $limits->(), qr/no barcodes/, 'says that it has no barcodes';
is $limits->( barcodes => ['1'] ),                                 q{}, 'nothing to say when it has them';
is $limits->( barcodes => ['1'], barcode_filter => 'whitespace' ), q{}, 'nor for the white space filter';
like $limits->( barcodes => ['1'], barcode_filter  => 'EAN13' ), qr/filter "EAN13"/, 'but for another filter';
like $limits->( barcodes => ['1'], barcode_plugins => 1 ),       qr/plugin/,         'and for a plugin';

done_testing;
