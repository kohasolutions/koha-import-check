package TestMarc;

use strict;
use warnings;

use Exporter   qw( import );
use File::Temp qw();
use JSON::PP   qw();
use MARC::Field;
use MARC::Record;

our @EXPORT_OK = qw( file_of profile_data record );

sub record {
    my ( $title, @items ) = @_;
    my $record = MARC::Record->new;
    $record->leader('     nam a22     4i 4500');
    $record->append_fields( MARC::Field->new( '245', '1', '0', a => $title ) );
    for my $item (@items) {
        my %value     = ( a => 'CPL', b => 'CPL', y => 'BK', %{$item} );
        my @subfields = map {
            my $code = $_;
            map { ( $code => $_ ) } ref $value{$code} ? @{ $value{$code} } : $value{$code}
            }
            grep { defined $value{$_} } sort keys %value;
        $record->append_fields( MARC::Field->new( '952', q{ }, q{ }, @subfields ) );
    }
    return $record;
}

sub file_of {
    my (@parts) = @_;
    my $file = File::Temp->new( SUFFIX => '.mrc' );
    binmode $file;
    for my $part (@parts) {
        my $bytes = ref $part ? $part->as_usmarc : $part;
        utf8::encode($bytes) if utf8::is_utf8($bytes);
        print {$file} $bytes;
    }
    close $file or die "Cannot write the test file: $!";
    return $file;
}

# The profile of examples/, which came from a real Koha, with some keys changed.
sub profile_data {
    my (%over) = @_;
    open my $in, '<:raw', 'examples/library.json' or die "Cannot read the example profile: $!";
    my $data = JSON::PP->new->decode( do { local $/ = undef; <$in> } );
    close $in or die $!;
    return { %{$data}, %over };
}

1;
