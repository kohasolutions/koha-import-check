#!/usr/bin/perl
# For each file: what the tool says, then what Koha's own import does with it, compared. run.sh starts it, on a throwaway
# database only, because every import is really committed. What Koha did is worked out from the saved rows and the values the
# file was made from, never from the tool.
use Modern::Perl;
use utf8;
use File::Temp;
use JSON;
use List::Util  qw( uniq );
use Time::HiRes qw( time );
use MARC::Field;
use MARC::File::XML ( BinaryEncoding => 'utf8', RecordFormat => 'MARC21' );
use MARC::Record;
use C4::Context;
use C4::ImportBatch
    qw( RecordsFromISO2709File RecordsFromMARCXMLFile BatchStageMarcRecords SetImportBatchItemAction SetImportBatchOverlayAction SetImportRecordMatches SetImportRecordOverlayStatus );
use Koha;
use Koha::BackgroundJobs;
use Koha::BackgroundJob::MARCImportCommitBatch;
use Koha::Database;
use Koha::Patrons;
use Koha::Contrib::ImportCheck;
use Koha::Contrib::ImportCheck::Profile;
use Koha::Contrib::ImportCheck::Source::Koha;

my ( $shard, $shards, $random, $only ) = @ARGV;
my $schema = Koha::Database->schema;
sub dbh { return C4::Context->dbh }
my ($dbname) = dbh()->selectrow_array('SELECT DATABASE()');
die "refusing to run on $dbname\n" unless $dbname =~ /^koha_importcheck_/;
my $staff = Koha::Patrons->search( { userid => 'koha' } )->next;
C4::Context->set_userenv( $staff->borrowernumber, $staff->userid, $staff->cardnumber, 'x', 'x', 'CPL', 'x', 1 );

my $known  = '3999900000001';
my %column = (
    a => 'homebranch',
    b => 'holdingbranch',
    p => 'barcode',
    y => 'itype',
    o => 'itemcallnumber',
    c => 'location',
    8 => 'ccode',
    d => 'dateaccessioned',
    r => 'datelastseen',
    g => 'price',
    v => 'replacementprice',
    7 => 'notforloan',
    1 => 'itemlost',
    0 => 'withdrawn',
    4 => 'damaged',
    l => 'issues',
    f => 'coded_location_qualifier',
    t => 'copynumber',
    i => 'stocknumber',
    z => 'itemnotes',
    2 => 'cn_source',
    j => 'stack',
    5 => 'restricted',
    6 => 'cn_sort'
);
my %kind = ( ( map { $_ => 'date' } qw( d r ) ), ( map { $_ => 'number' } qw( g v 7 1 0 4 l j 5 ) ) );
my %list = (
    c => 'LOC',
    8 => 'CCODE',
    7 => 'NOT_LOAN',
    1 => 'LOST',
    0 => 'WITHDRAWN',
    4 => 'DAMAGED',
    5 => 'RESTRICTED',
    j => 'STACK'
);
my %of_record = ( c => 'itemtype', h => 'cn_class', i => 'cn_item', 2 => 'cn_source' );

my $n = 0;
sub item { return { a => 'CPL', b => 'CPL', y => 'BK', p => sprintf( 'KIC%06d', ++$n ), @_ } }
sub rec  { my ( $items, %more ) = @_; return { title => "Book $n", items => $items, %more } }
sub one  { return [ rec( [ item() ] ), rec( [ item(@_) ] ), rec( [ item() ] ) ] }

sub codes {
    my @codes = @_;
    return [ rec( [ item() ] ), ( map { rec( [ item( p => $_ ) ] ) } @codes ), rec( [ item() ] ) ];
}

my @cases = (
    [ 'good' => sub { one() } ],
    (
        map {
            my @v = @$_;
            [ "item @v" => sub { one(@v) } ]
        } [ a => 'NOPE' ],
        [ b => 'NOPE' ],
        [ a => ' CPL' ],
        [ a => 'cpl ' ],
        [ a => undef ],
        [ b => undef ],
        [ a => '0' ],
        [ a => '' ],
        [ a => 'CPL       XX' ],
        [ a => 'NOPE      XX' ],
        [ a => [ 'CPL', 'MPL' ] ],
        [ a => [ 'CPL', 'CPL' ] ],
        [ a => 'CPĻ' ],
        [ y => 'NOPE' ],
        [ y => undef ],
        [ y => 'bk' ],
        [ y => 'LONGTYPE123' ],
        [ y => [ 'BK', 'CF' ] ],
        [ y => ' BK' ],
        [ o => 'x' x 255 ],
        [ o => 'x' x 256 ],
        [ o => 'x' x 255 . '   ' ],
        [ f => 'ABCDEFGHIJK' ],
        [ t => 'x' x 33 ],
        [ i => 'x' x 81 ],
        [ z => 'x' x 9000 ],
        [ 6 => 'x' x 256 ],
        [ 6 => 'x' x 256, o => '025' ],
        [ 2 => 'x' x 11 ],
        [ c => 'NOPE' ],
        [ c => 'cart' ],
        [ c => 'x' x 81 ],
        [ 8 => 'NOPE' ],
        [ 7 => '-1' ],
        [ 7 => '-2' ],
        [ 7 => 'yes' ],
        [ 1 => '01' ],
        [ 1 => '99' ],
        [ 1 => '1000' ],
        [ 1 => '1.4' ],
        [ 0 => 'x' ],
        [ 4 => '1' ],
        [ 5 => 'x' ],
        [ 5 => '9' ],
        [ j => '7' ],
        (
            map { [ d => $_ ] } '2020-12-31', '20201231',
            '2020/1/5',                       '2020.1.5',
            '2020-12-31 10:00:00',            '2024-02-29',
            '31/12/2020',                     '2020',
            '2020-13-01',                     '2023-02-29',
            '2020-02-30',                     '0000-00-00',
            '2020-00-10',                     '2020-01-00',
            'May 2020',                       '201231',
            '20-12-31',                       '31/12/20',
            '1/2/20',                         '99-1-1',
            '2020 12 31',                     '2020-12-31T10:00:00',
            '2020-12-31.',                    '2020-12-31 x',
            '20201231x',                      '2020-12-311',
            ' 2020-12-31',                    '2020-12-31x',
            '2020-1-5'
        ),
        [ r => '2020-12-31 10:00:00' ],
        [ r => '31/12/2020' ],
        [ r => '20201231' ],
        (
            map { [ g => $_ ] } '500',
            '12.5',     '.5',  '12.555', '999999.99', '999999.995', '1000000', '-3', '1e3', ' 5', '5 ', 'Rs 500',
            '1,250.00', 'Inf', 'NaN',    '0x10', '0.00'
        ),
        [ l => '32767' ],
        [ l => '40000' ],
        [ l => '-40000' ],
        [ l => '12a' ],
        [ q => 'nonsense' ],
        [ 9 => '1' ],
        [ 9 => 'x' ]
    ),
    (
        map {
            my $v = $_;
            [ 'barcode ' . ( length $v > 40 ? length $v : $v ) => sub { codes($v) } ]
        } 'L' x 32,
        'M' x 33,
        '  ' . 'O' x 32 . '  ',
        "\x07" . 'P' x 32,
        'ك' x 32,
        'ل' x 33,
        "$known ",
        " $known",
        $known, '   ',
        "\t$known",
        "$known\x{A0}",
        "\x{6F3}999900000001"
    ),
    [ 'barcode missing'           => sub { codes(undef) } ],
    [ 'barcodes in one item'      => sub { codes( [ 'J1',     'J2' ] ) } ],
    [ 'barcodes, long together'   => sub { codes( [ 'K' x 20, 'L' x 20 ] ) } ],
    [ 'barcode twice'             => sub { codes( 'T1',           't1' ) } ],
    [ 'barcode, then space first' => sub { codes( 'T2',           ' T2' ) } ],
    [ 'space first, then barcode' => sub { codes( ' T3',          'T3' ) } ],
    [ 'long, same start'          => sub { codes( 'N' x 32 . '1', 'N' x 32 . '2' ) } ],
    [ 'long, then its start'      => sub { codes( 'Q' x 32 . '1', 'Q' x 32 ) } ],
    [ 'its start, then long'      => sub { codes( 'R' x 32,       'R' x 32 . '1' ) } ],
    [ 'only spaces, twice'        => sub { codes( '  ',           '   ' ) } ],
    [ 'same but for accents'      => sub { codes( 'CAFÉ1',        'cafe1' ) } ],
    [ 'letters kept apart'        => sub { codes( 'ŁØ1',          'LO1' ) } ],
    [ 'Urdu digits'               => sub { codes( 'U۱۲',          'U12' ) } ],
    [ 'Arabic letters'            => sub { codes( 'أب1',          'اب1' ) } ],
    [ 'two emoji'                 => sub { codes( 'E😀',           'E😁' ) } ],
    [ 'joiner inside'             => sub { codes( "ZW\x{200C}1",  'ZW1' ) } ],
    [ 'twice in one record'       => sub { [ rec( [ item( p => 'V1' ), item( p => 'V1' ), item() ] ) ] } ],
    [ 'no items'                  => sub { [ rec( [] ), rec( [ item() ] ) ] } ],
    [ 'filter whitespace'         => sub { codes( 'F 1', 'F1', 'F2', 'F 2' ) }, { filter => 'whitespace' } ],
    [ 'filter libsuite8'          => sub { codes( '0012', '12',       'a7' ) }, { filter => 'libsuite8' } ],
    [ 'filter T-prefix'           => sub { codes( '17',   'T0000017', '18' ) }, { filter => 'T-prefix' } ],
    (
        map {
            my @v = @$_;
            [ "942 "
                    . join( q{ }, map { substr $_, 0, 20 } %{ $v[1] } ) =>
                    sub { [ rec( [ item() ] ), rec( [ item( y => undef ) ], @v ), rec( [ item() ] ) ] } ],
                [     "942 "
                    . join( q{ }, map { substr $_, 0, 20 } %{ $v[1] } )
                    . ", no items" => sub { [ rec( [ item() ] ), rec( [], @v ), rec( [ item() ] ) ] } ]
        } [ r942 => { c => 'BK' } ],
        [ r942 => { c => 'NOPE' } ],
        [ r942 => { c => [ 'BK', 'CF' ] } ],
        [ r942 => { c => 'LONGTYPE123' } ],
        [ r942 => { c => 'BK', h => 'x' x 30 } ],
        [ r942 => { c => 'BK', h => 'x' x 31 } ],
        [ r942 => { c => 'BK', 2 => 'x' x 11 } ],
        [ r942 => { c => 'BK', m => 'x' x 11 } ]
    ),
    (
        map {
            my ( $name, @v ) = @$_;
            map {
                my $xml = $_;
                [
                    "$name, "
                        . ( $xml ? 'MARCXML' : 'ISO 2709' ) =>
                        sub { my $c = one(); $c->[1] = { %{ $c->[1] }, @v }; $c },
                    { xml => $xml }
                ]
            } 0, 1
        } [ 'no title', title => undef ],
        [ 'empty title',              title => ' ' ],
        [ 'Urdu title',               title => 'اردو ادب کی تاریخ' ],
        [ 'leader/09 blank, Urdu',    title => 'کتاب', flag => ' ' ],
        [ 'leader/09 blank, French',  title => 'Café', flag => ' ' ],
        [ 'leader/09 blank, English', title => 'Tea',  flag => ' ' ],
        [
            'leader/09 blank, Urdu call number',
            flag  => ' ',
            items => [ { a => 'CPL', b => 'CPL', y => 'BK', o => 'ادب 12' } ]
        ]
    ),
    (
        map {
            my ( $name, $change ) = @$_;
            [ $name => sub { my $c = one(); $c->[1] = { %{ $c->[1] }, title => 'Café society', change => $change }; $c }
            ]
        } [ 'text in Latin-1' => sub { $_[0] =~ s/\xC3\xA9/\xE9/r } ],
        [ 'cut short'            => sub { substr( $_[0], 0, length( $_[0] ) - 40 ) . "\x1D" } ],
        [ 'cut in the directory' => sub { substr( $_[0], 0, 40 ) . "\x1D" } ],
        [ 'wrong length'         => sub { $_[0] =~ s/\A\d{5}/00999/r } ],
        [ 'length no number'     => sub { $_[0] =~ s/\A\d{5}/abcde/r } ],
        [ 'not MARC'             => sub { "hello\x1D" } ],
        [ 'line ends'            => sub { "\r\n$_[0]\r\n" } ]
    ),
    (
        map {
            my ( $name, $at, $change ) = @$_;
            [ "MARCXML $name" => sub { my $c = one(); $c->[$at]{change} = $change; $c }, { xml => 1 } ]
        } [ 'with & alone' => 1, sub { $_[0] =~ s/Book/A & B/r } ],
        [ 'with a bad tag'   => 1, sub { $_[0] =~ s/tag="245"/tag="24"/r } ],
        [ 'bad at the start' => 0, sub { $_[0] =~ s/Book/A & B/r } ],
        [ 'cut at the end'   => 2, sub { substr $_[0], 0, -30 } ]
    ),
    (
        map {
            my ( $name, $matched, @codes ) = @$_;
            [ "replace: $name" => sub { codes(@codes) }, { replace => 1, matched => $matched } ]
        } [ 'known barcode', 1, $known ],
        [ 'known, space first',    1, " $known" ],
        [ 'new barcode',           1, 'W1' ],
        [ 'new twice',             1, 'W2', 'W2' ],
        [ 'new, then space first', 1, 'W3', ' W3' ],
        [ 'no match',              0, $known ]
    ),
);

# Random files: many problems at once. The seed makes them the same each time.
sub pick { my (@from) = @_; return $from[ rand @from ] }
my %pool = (
    a => [ ('CPL') x 40, 'cpl',        'MPL',  'FFL ', undef, 'NOPE', ' CPL' ],
    b => [ ('CPL') x 40, 'mpl',        undef,  'NOPE' ],
    y => [ ('BK') x 6,   'cf',         'NOPE', undef,  'LONGTYPE123' ],
    c => [ (undef) x 4,  'CART',       'gen',  'ROOF', [ 'CART', 'GEN' ] ],
    8 => [ (undef) x 4,  'FIC',        'nope' ],
    d => [ (undef) x 5,  '2020-12-31', '20200101', '31/12/2020', '2020',    '2020-2-30' ],
    g => [ (undef) x 4,  '12.50',      'Rs 5',     '1,200',      '2000000', '0' ],
    7 => [ (undef) x 6,  '1',          '-1',       '55',         'yes',     '300' ],
    1 => [ (undef) x 6,  '1',          '02',       '88',         'lost' ],
    l => [ (undef) x 6,  '12',         '99999' ],
    o => [ (undef) x 3,  '025.1 ABC',  'ادب 12', 'x' x 300 ],
    z => [ (undef) x 3,  'note',       'نوٹ' ],
    f => [ (undef) x 9,  'x' x 12 ]
);
for my $seed ( 1 .. $random ) {
    push @cases, [
        "random $seed" => sub {
            srand( ( $ENV{SEED} || 1000 ) + $seed );
            my $start    = "S$seed";
            my @barcodes = (
                ( map { "$start-$_" } 1 .. 14 ),
                lc "$start-1",
                "$start-2 ", " $start-3", "$start-\x{6F4}",
                $start . 'Y' x 40,
                $start . 'Y' x 41,
                $known, undef
            );
            return [
                map {
                    rec(
                        [
                            map {
                                my $i = { map { $_ => pick( @{ $pool{$_} } ) } keys %pool };
                                $i->{p} = pick(@barcodes);
                                $i
                            } 1 .. pick( 0, 1, 1, 2, 3 )
                        ],
                        title => pick( ("Random $_") x 9, undef, 'کتاب' ),
                        r942  => { c => pick( 'BK', 'BK', undef, 'NOPE' ), h => pick( ('005') x 9, 'x' x 35 ) }
                    )
                } 1 .. 8
            ];
        },
        { xml => $seed % 3 == 0 }
    ];
}

sub flat {
    my ($v) = @_;
    return map { my $x = $_; utf8::upgrade($x); $x } grep { defined && $_ ne '' } ref $v ? @$v : $v;
}

# The value Koha would fill in: different ones joined.
sub joined {
    my @v = uniq( grep { $_ } map { tr/\x00-\x08//dr } flat( $_[0] ) );
    return @v ? join( ' | ', @v ) : undef;
}

sub bytes {
    my ( $r, $xml ) = @_;
    my $m = MARC::Record->new;
    $m->leader('     nam a22        4500');
    $m->append_fields( MARC::Field->new( '245', '1', '0', a => flat( $r->{title} ) ) ) if defined $r->{title};
    $m->append_fields( MARC::Field->new( '500', ' ', ' ', a => 'A note' ) );
    my @s = map {
        my $c = $_;
        map { $c => $_ } flat( $r->{r942}{$c} )
    } sort keys %{ $r->{r942} // {} };
    $m->append_fields( MARC::Field->new( '942', ' ', ' ', @s ) ) if @s;
    for my $i ( @{ $r->{items} } ) {
        my @v = map {
            my $c = $_;
            map { $c => $_ } flat( $i->{$c} )
        } sort keys %$i;
        $m->append_fields( MARC::Field->new( '952', ' ', ' ', @v ) ) if @v;
    }
    my $b = $xml ? $m->as_xml_record('MARC21') : $m->as_usmarc;
    $b =~ s/<\?xml.*?\?>\s*// if $xml;
    if ($xml) { $b =~ s/[\x00-\x08]//g }
    utf8::encode($b) if utf8::is_utf8($b);
    if ( defined $r->{flag} ) { $xml ? $b =~ s/(<leader>.{9})a/$1$r->{flag}/ : substr( $b, 9, 1, $r->{flag} ) }
    $b = $r->{change}->($b) if $r->{change};
    return $b;
}

sub says {    # the tool, in the words both sides are compared in
    my ( $path, $o, $count ) = @_;
    my $source  = Koha::Contrib::ImportCheck::Source::Koha->new;
    my $profile = Koha::Contrib::ImportCheck::Profile->new( $source->profile_data, $source );
    my $report  = Koha::Contrib::ImportCheck->new( profile => $profile, items => $o->{replace} ? 'replace' : 'add' )
        ->check_file($path);
    $schema->storage->disconnect;    # the session was read only
    my @f = $report->findings;

    # The report warns that these items are left out, but cannot know which: nothing else is said about them.
    @f = grep { !$_->{item} } @f if $o->{replace} && !$o->{matched};
    my ($stop) = sort { $a <=> $b } map { $_->{record} } grep { $_->{effect} eq 'stops' } @f;
    my %left   = map  { ( "$_->{record} $_->{item}" => 1 ) } grep { $_->{effect} eq 'skipped' && $_->{item} } @f;
    my %lost   = map  { ( $_->{record}              => 1 ) } grep { $_->{effect} eq 'skipped' && !$_->{item} } @f;
    my @say;
    for my $f (@f) {
        my ( $r, $c, $e ) = @$f{qw( record code effect )};
        next if $stop && $r >= $stop;
        next if $e eq 'note' || $e eq 'stops';
        next if $f->{item} && ( $lost{$r} || $left{"$r $f->{item}"} && $e ne 'skipped' );
        next if $lost{$r}  && $e ne 'skipped';
        if ( $c eq 'record-unreadable' ) {
            push @say, map { "$_ unreadable" } $f->{koha} =~ /nothing from here/ ? ( $r .. $count ) : $r;
            next;
        }
        push @say,
            "$r "
            . (
              $c eq 'library-missing'       ? "no $f->{column}"
            : $c eq 'itemtype-missing'      ? 'no type'
            : $c eq 'itemtype-unknown'      ? 'unknown type'
            : $c eq 'value-not-authorised'  ? "not listed $f->{column}"
            : $c eq 'title-missing'         ? 'no title'
            : $c eq 'barcode-joined'        ? 'joined'
            : $c eq 'record-value-too-long' ? ( $e eq 'skipped' ? 'lost' : "changed $f->{field}" )
            : $c =~ /\A(?:record-damaged|encoding-other|encoding-lost)\z/ ? 'loss'
            : $c =~ /\Abarcode-(?:exists|twice)\z/       ? ( $e eq 'skipped' ? 'left out' : 'replaced' )
            : $c =~ /\A(?:value-too-long|date-|number-)/ ? "changed $f->{column}"
            :                                              "? $c"
            );
    }
    push @say, "$stop stop" if $stop;
    my %loss;
    @say = grep { !/loss/ || !$loss{$_}++ } @say;
    return ( [ sort { $a cmp $b } @say ], $report );
}

sub same_text {
    my ( $x, $y ) = map { s/\s+\z//r } @_;
    return $x eq $y;
}

sub changed {
    my ( $code, $v, $saved ) = @_;
    return 1 if !defined $saved;
    my $kind = $kind{$code} // 'text';
    if ( $kind eq 'number' ) {
        return $v !~ /\A\s*[+-]?(?:\d+[.]?\d*|[.]\d+)(?:e\d+)?\s*\z/i
            || (
            $code =~ /[gv]/
            ? sprintf( '%.2f', $saved ) ne sprintf( '%.2f', $v + ( $v < 0 ? -1e-9 : 1e-9 ) )
            : abs( $saved - $v ) > 0.5001
            );
    }
    if ( $kind eq 'date' ) {
        my @d = $v =~ /\A\s*(\d{4})\D?(\d{1,2})\D?(\d{1,2})/;
        return !@d || $saved =~ /\A0000/ || substr( $saved, 0, 10 ) ne sprintf '%04d-%02d-%02d', @d;
    }
    return !same_text( $v, $saved );
}

sub did {    # what Koha did, from its tables
    my ( $bid, $status, $records, $o ) = @_;
    my %row = map { $_->{record_sequence} => $_ } @{
        dbh()->selectall_arrayref(
            'SELECT ir.*, ib.title AS staged_title, ib.matched_biblionumber FROM import_records ir JOIN import_biblios ib USING (import_record_id) WHERE import_batch_id=?',
            { Slice => {} },
            $bid
        )
    };
    my ( @did, %owner );
    for my $r ( 1 .. @$records ) {
        my $was = $records->[ $r - 1 ];
        my $row = $row{$r};
        if ( !$row || $o->{xml} && $r > 1 && $was->{change} ) { push @did, "$r unreadable"; next }
        if ( $status eq 'failed' && $row->{status} eq 'staged' ) { push @did, "$r stop"; last }
        my $b =
            dbh()
            ->selectrow_hashref(
            'SELECT b.title, bi.* FROM biblio b JOIN biblioitems bi USING (biblionumber) WHERE biblionumber=?',
            undef, $row->{matched_biblionumber} );
        if ( !$b ) { push @did, "$r lost"; next }
        if ( !$o->{matched} ) {
            if ( ( $b->{title} // '' ) !~ /\S/ ) { push @did, "$r no title" }
            my $loss = defined $was->{title} && $was->{title} =~ /\S/ && !same_text( $was->{title}, $b->{title} // '' );
            my ($xml) = dbh()->selectrow_array( 'SELECT metadata FROM biblio_metadata WHERE biblionumber=?',
                undef, $row->{matched_biblionumber} );
            my ($saved) = map { $_->subfield( '245', 'a' ) } MARC::Record->new_from_xml( $xml, 'UTF-8' );
            $loss ||= defined $was->{title} && $was->{title} =~ /\S/ && !same_text( $was->{title}, $saved // '' );
            my ($items) = dbh()->selectrow_array( 'SELECT COUNT(*) FROM import_items WHERE import_record_id=?',
                undef, $row->{import_record_id} );
            $loss ||= $items != grep {
                my $i = $_;
                grep { flat( $i->{$_} ) } keys %$i
            } @{ $was->{items} };
            push @did, "$r loss" if $loss;
            for my $c ( sort keys %of_record ) {
                my $v = joined( $was->{r942}{$c} ) // next;
                push @did, "$r changed 942 \$$c" if !same_text( $v, $b->{ $of_record{$c} } // '' );
            }
        }
        my @rows = @{
            dbh()->selectall_arrayref(
                'SELECT * FROM import_items WHERE import_record_id=? ORDER BY import_items_id',
                { Slice => {} },
                $row->{import_record_id}
            )
        };
        next if @rows != @{ $was->{items} };
        for my $k ( 0 .. $#rows ) {
            my ( $i, $ii ) = ( $was->{items}[$k], $rows[$k] );
            if ( $ii->{status} eq 'error' )  { push @did, "$r left out";  next }
            if ( $ii->{status} eq 'staged' ) { push @did, "$r not taken"; next }
            my $s =
                dbh()
                ->selectrow_hashref(
                $ii->{itemnumber} ? 'SELECT * FROM items WHERE itemnumber=?' : 'SELECT * FROM items WHERE barcode=?',
                undef, $ii->{itemnumber} // joined( $i->{p} ) );
            if ( !$s ) { push @did, "$r item vanished"; next }
            push @did, "$r replaced" if $owner{ $s->{itemnumber} }++;
            for my $c ( sort keys %column ) {
                my $name = $column{$c};
                my $v    = joined( $i->{$c} );
                if ( $c =~ /[ab]/ && !defined $s->{$name} ) { push @did, "$r no $name"; next }
                if ( $list{$c} && $s->{$name} ) {
                    my ($all) =
                        dbh()
                        ->selectrow_array( 'SELECT COUNT(*) FROM authorised_values WHERE category=?', undef,
                        $list{$c} );
                    my ($has) =
                        dbh()
                        ->selectrow_array(
                        'SELECT COUNT(*) FROM authorised_values WHERE category=? AND authorised_value=?',
                        undef, $list{$c}, $s->{$name} );
                    push @did, "$r not listed $name" if $all && !$has;
                }
                next if !defined $v || $c eq '6' && ( $i->{o} || $i->{2} );
                push @did, "$r joined" if $c eq 'p' && $v =~ / \| /;
                next if $c eq 'p' && $o->{filter};
                $v =~ s/\A\s+// if $c eq 'p';
                push @did, "$r changed $name" if changed( $c, $v, $s->{$name} );
            }
            if ( !defined $s->{itype} ) { push @did, "$r no type" }
            else {
                push @did, "$r unknown type"
                    if !dbh()->selectrow_array( 'SELECT COUNT(*) FROM itemtypes WHERE itemtype=?', undef, $s->{itype} );
            }
        }
    }
    return [ sort { $a cmp $b } @did ];
}

my ( $i, $agree, @differ, %seen, %time ) = ( -1, 0 );
for my $case (@cases) {
    my ( $name, $make, $o ) = @$case;
    $o //= {};
    next if ++$i % $shards != $shard || $only && $name !~ /$only/;
    my @warn;
    local $SIG{__WARN__} = sub { push @warn, "$_[0]" };
    my $records = $make->();
    my $tmp     = File::Temp->new( SUFFIX => '.mrc' );
    binmode $tmp;
    my $data = join '', map { bytes( $_, $o->{xml} ) } @$records;
    $data =
        qq{<?xml version="1.0" encoding="UTF-8"?><collection xmlns="http://www.loc.gov/MARC21/slim">$data}
        . ( $name =~ /cut at the end/ ? '' : '</collection>' )
        if $o->{xml};
    print $tmp $data;
    close $tmp;
    C4::Context->set_preference( 'itemBarcodeInputFilter', $o->{filter} ) if $o->{filter};
    my ( $says, $did, $status, $report );
    my $t   = time;
    my $lap = sub { $time{ $_[0] } += time - $t; $t = time };
    my $ok  = eval {
        ( $says, $report ) = says( $tmp->filename, $o, scalar @$records );
        $lap->('tool');
        my ( $errors, $read );
        {
            local $/ = $/;
            ( $errors, $read ) =
                $o->{xml}
                ? RecordsFromMARCXMLFile( $tmp->filename, 'UTF-8' )
                : RecordsFromISO2709File( $tmp->filename, 'biblio', 'UTF-8' );
        }
        my ($bid) = BatchStageMarcRecords( 'biblio', 'UTF-8', $read, "kic-$i", undef, '', '', 1, 0 );
        SetImportBatchItemAction( $bid, 'replace' ) if $o->{replace};
        if ( $o->{matched} ) {
            SetImportBatchOverlayAction( $bid, 'ignore' );
            my ($bn) = dbh()->selectrow_array( 'SELECT biblionumber FROM items WHERE barcode=?', undef, $known );
            for my $irid (
                @{
                    dbh()->selectcol_arrayref( 'SELECT import_record_id FROM import_records WHERE import_batch_id=?',
                        undef, $bid )
                }
                )
            {
                SetImportRecordMatches( $irid, { record_id => $bn, score => 1000 } );
                SetImportRecordOverlayStatus( $irid, 'auto_match' );
            }
        }
        $lap->('stage');
        my $args = { import_batch_id => $bid, frameworkcode => '', overlay_framework => '' };
        my $job  = Koha::BackgroundJobs->find( Koha::BackgroundJob::MARCImportCommitBatch->new->enqueue($args) )
            ->_derived_class;
        $job->process($args);
        $job->discard_changes;
        $status = $job->status;
        $schema->storage->disconnect;    # another connection sees only what was really saved
        $lap->('commit');
        $did = did( $bid, $status, $records, $o );
        $did = [ grep { !/not taken/ } @$did ]
            if $o->{replace} && !$o->{matched} && $report->as_text =~ /leaves out the items of every record/;
        1;
    };
    my $died = $@;
    $lap->('look');
    $schema->storage->disconnect;
    C4::Context->set_preference( 'itemBarcodeInputFilter', '' ) if $o->{filter};
    if ( $ok && "@$says" eq "@$did" ) { $agree++; $seen{s/\A\d+ //r}++ for @$did; next }
    my ( %a, %b );
    $a{$_}++ for @{ $says // [] };
    $b{$_}++ for @{ $did  // [] };
    my @tool    = grep { ( $a{$_} // 0 ) > ( $b{$_} // 0 ) } sort keys %a;
    my @koha    = grep { ( $b{$_} // 0 ) > ( $a{$_} // 0 ) } sort keys %b;
    my ($first) = sort { $a <=> $b } map { /\A(\d+)/ } @tool, @koha;
    push @differ,
        {
        case    => $name,
        says    => \@tool,
        did     => \@koha,
        records => [ map { my %r = %$_; delete $r{change}; \%r } @$records[ 0 .. ( $first // 1 ) - 1 ] ],
        status  => $status,
        $ok ? () : ( died => "$died" ),
        log => [ map { substr s/\s+/ /gr, 0, 220 } grep { !/broker|STOMP/ } @warn[ 0 .. ( $#warn > 2 ? 2 : $#warn ) ] ]
        };
}
print "\n###JSON###"
    . JSON->new->ascii->canonical->encode(
    {
        koha   => Koha::version(),
        files  => $agree + @differ,
        agree  => $agree,
        differ => \@differ,
        time   => \%time,
        seen   => \%seen
    }
    ) . "\n";
