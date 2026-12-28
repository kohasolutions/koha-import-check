use strict;
use warnings;

use File::Temp qw();
use Test::More;

sub run {
    my (@args) = @_;
    my $err = File::Temp->new;
    open my $out, q{-|}, 'sh', '-c', 'err=$1; shift; exec "$@" 2>"$err"', 'sh', "$err", $^X, 'bin/koha-import-check',
        @args
        or die $!;
    my $text = do { local $/ = undef; <$out> };
    close $out;
    my $code = $? >> 8;
    open my $in, '<', "$err" or die $!;
    return (
        $code, $text // q{},
        do { local $/ = undef; <$in> }
            // q{}
    );
}
my @profile = ( '--profile', 'examples/library.json' );

my ( $code, $out, $err ) = run( @profile, 'examples/books.mrc' );
is $code, 2, 'the sample: 2';
like $out, qr/5 records, 5 items\.\nKoha's import would stop at record 3\./, 'its report';
is $err, q{}, 'nothing on the error output';

for my $format (qw( json csv )) {
    ( $code, $out ) = run( @profile, '--format', $format, 'examples/books.mrc' );
    is $code, 2, "$format: the same exit code";
    like $out, qr/library-unknown/, "$format: the findings";
}
my %cannot = (
    'no file'              => [ [@profile],             qr/Give one MARC file/ ],
    'no profile'           => [ ['examples/books.mrc'], qr/No profile was given and Koha cannot be used here/ ],
    'a missing file'       => [ [ @profile, 'no.mrc' ], qr/Cannot open no\.mrc/ ],
    'a missing profile'    => [ [ '--profile', 'no.json', 'examples/books.mrc' ],      qr/Cannot open the profile/ ],
    'an unknown format'    => [ [ @profile, '--format', 'pdf', 'examples/books.mrc' ], qr/text, json or csv/ ],
    'unknown --items'      => [ [ @profile, '--items', 'x', 'examples/books.mrc' ],    qr/add or replace/ ],
    'barcodes for nothing' => [ [ @profile, '--with-barcodes', 'examples/books.mrc' ], qr/goes with --save-profile/ ],
    'a profile from a profile' => [ [ @profile, '--save-profile', 'x.json' ],     qr/leave --profile out/ ],
    'an unknown option'        => [ [ @profile, '--nope', 'examples/books.mrc' ], qr/nope/ ],
);
for my $name ( sort keys %cannot ) {
    ( $code, $out, $err ) = run( @{ $cannot{$name}[0] } );
    is $code, 3, "$name: 3, never mistaken for a result";
    like $err,   $cannot{$name}[1], '... with the reason';
    unlike $err, qr/ line \d+\./,   '... and no line of our code';
}

done_testing;
