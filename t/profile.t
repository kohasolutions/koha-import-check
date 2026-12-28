use strict;
use warnings;
use utf8;

use Test::More;
use TestMarc qw( profile_data );

use Koha::Contrib::ImportCheck::Profile;

my $class   = 'Koha::Contrib::ImportCheck::Profile';
my $profile = $class->new( profile_data( libraries => [ 'CPL', 'Été' ] ) );

ok $profile->has_library($_),  "has the library \"$_\"" for 'CPL',  'cpl', 'CPL  ', 'ete';
ok !$profile->has_library($_), "has no library \"$_\""  for ' CPL', 'CP',  'CPLX',  q{};
is $profile->item_tag,  '952', 'the item field';
is $profile->is_strict, 0,     'not strict';

my %wrong = (
    'another format' => [ { format      => 2 },                                                 qr/format 2/ ],
    'UNIMARC'        => [ { marcflavour => 'UNIMARC' },                                         qr/Only MARC21/ ],
    'no libraries'   => [ { libraries   => [] },                                                qr/no libraries/ ],
    'no item fields' => [ { item_fields => {} },                                                qr/no item fields/ ],
    'a bad subfield' => [ { item_fields => { barcode => { tag => '952', subfield => 'pp' } } }, qr/fills barcode/ ],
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

done_testing;
