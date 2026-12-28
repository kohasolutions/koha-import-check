package TestMarc;

use strict;
use warnings;

use Exporter   qw( import );
use File::Temp qw();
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

sub profile_data {
    my (%over) = @_;
    my %max = (
        homebranch      => [ a => 10 ],
        holdingbranch   => [ b => 10 ],
        itype           => [ y => 10 ],
        barcode         => [ p => 32 ],
        itemcallnumber  => [ o => 255 ],
        dateaccessioned => ['d']
    );
    return {
        format           => 1,
        koha_version     => '26.11.00.000',
        marcflavour      => 'MARC21',
        strict_sql_modes => 0,
        libraries        => [qw( CPL MPL )],
        item_fields => { map { $_ => { tag => '952', subfield => $max{$_}[0], max_length => $max{$_}[1] } } keys %max },
        %over,
    };
}

1;
