package Koha::Contrib::ImportCheck::Reader;

use strict;
use warnings;

use Carp qw( croak );
use MARC::File::USMARC;
use MARC::File::XML;

# What the MARC module warns about and Koha still imports whole.
my $HARMLESS = qr/\A(?:Invalid record (?:length|terminator)|Invalid indicator|Entirely empty subfield)/;

sub new {
    my ( $class, $path ) = @_;
    open my $fh, '<:raw', $path or croak "Cannot open $path: $!";    ## no critic (RequireBriefOpen)
    croak "$path is a folder" if -d $fh;
    my $start = q{};
    read( $fh, $start, 512 ) // croak "Cannot read $path: $!";
    seek $fh, 0, 0 or croak "Cannot read $path: $!";
    my $is_xml = $start =~ /\A(?:\xEF\xBB\xBF)?\s*</;
    return bless { fh => $fh, number => 0, format => $is_xml ? 'MARCXML' : 'ISO 2709' }, $class;
}

sub format { return $_[0]{format} }    ## no critic (ProhibitBuiltinHomonyms)

sub next {    ## no critic (ProhibitBuiltinHomonyms)
    my ($self) = @_;
    return if $self->{ended};
    my $read = $self->{format} eq 'MARCXML' ? $self->_next_xml : $self->_next_iso;
    if ( !$read ) {
        $self->{ended} = 1;
        return;
    }
    $read->{number} = ++$self->{number};
    return $read;
}

# As C4::ImportBatch::RecordsFromISO2709File: cut at the end-of-record mark, white space around a record dropped.
sub _next_iso {
    my ($self) = @_;
    local $/ = "\x1D";
    while ( defined( my $raw = readline $self->{fh} ) ) {
        $raw =~ s/\A\s+//;
        $raw =~ s/\s+\z//;
        next if $raw eq q{};
        return _decode_iso($raw);
    }
    return;
}

sub _decode_iso {
    my ($raw)  = @_;
    my $text   = $raw;
    my $is_utf = utf8::decode($text);

    # Koha reads the text of such a record as UTF-8 whatever its leader says (C4::Charset::MarcToUTF8Record).
    my @notes;
    push @notes, { code => 'encoding-other' } if !$is_utf;
    push @notes, { code => 'encoding-flag' }  if $is_utf && $raw =~ /[^\x00-\x7F]/ && substr( $raw, 9, 1 ) ne 'a';
    substr $raw, 9, 1, $is_utf ? 'a' : q{ } if length $raw > 24;
    my @warnings;
    my $record = eval {
        local $SIG{__WARN__} = sub { push @warnings, $_[0] };
        MARC::File::USMARC->decode($raw);
    };
    push @warnings, $record->warnings if $record;
    if ( $record && $record->fields ) {
        my ($damage) = grep { !/$HARMLESS/ } @warnings;
        push @notes, { code => 'record-damaged', value => _plain($damage) } if $damage;
        return { record => $record, notes => \@notes };
    }
    return {
        error => _plain( $@ || $warnings[0] || 'It holds no fields' ),
        koha  => 'leaves-out'
    };
}

# As MARC::File::XML, which Koha uses: the file is cut as text at the end of each record, and each piece is read alone.
sub _next_xml {
    my ($self) = @_;
    my $fh = $self->{fh};
    return if eof $fh;
    local $/ = 'record>';
    my $xml = readline $fh;
    return if $xml !~ /<(?:[^:<>]+:)?record[\s>\/]/ && eof $fh;
    $xml .= readline($fh) // q{} if $xml !~ m{</(?:[^:<>]+:)?record>\z};
    $xml =~ s/.*?<((?:[^:<>]+:)?)record.*?>/<$1record>/s;

    if ( $xml !~ m{<((?:[^:<>]+:)?)record>.*</\1record>}s ) {
        $self->{ended} = 1;
        return { error => 'The record has no end', koha => 'ends' };
    }
    $xml =~ s{<([^:<>]+):record>}{<$1:record xmlns:$1="http://www.loc.gov/MARC21/slim">};
    my $record = eval { MARC::File::XML->decode( $xml, 'UTF-8' ) };
    if ($record) {
        $self->{has_record} = 1;

        # Without the UTF-8 mark in the leader Koha takes the text of MARCXML for MARC-8 and changes it.
        my $lost = substr( $record->leader, 9, 1 ) ne 'a' && $record->as_formatted =~ /[^\x00-\x7F]/;
        return { record => $record, notes => [ $lost ? { code => 'encoding-lost' } : () ] } if $record->fields;
        return { error => 'It holds no fields', koha => 'leaves-out' };
    }
    my $error = _plain($@);
    return { error => $error, koha => 'repeats' } if $self->{has_record};
    $self->{ended} = 1;
    return { error => $error, koha => 'ends' };
}

sub _plain {
    my ($message) = @_;
    $message = "$message";
    $message =~ s/ at \S+ line \d+.*//s;
    $message =~ s/ in record \d+\s*\z//;    # the count of the MARC module, which starts again for each record
    $message =~ s/\s+/ /g;
    $message =~ s/\A | \z//g;
    return $message;
}

1;

__END__

=encoding utf8

=head1 NAME

Koha::Contrib::ImportCheck::Reader - one MARC record at a time, from ISO 2709 or MARCXML

=head1 SYNOPSIS

    my $reader = Koha::Contrib::ImportCheck::Reader->new('books.mrc');
    while ( my $read = $reader->next ) {
        # { number => 1, record => MARC::Record, notes => [ { code => 'encoding-flag' } ] } or { number => 2, error => 'why', koha => 'repeats' }
    }

=head1 DESCRIPTION

Only one record is in memory at a time. A record that cannot be read is given back with an C<error> and with what Koha
does at that place (C<koha>):

=over 4

=item C<leaves-out>

Koha leaves the record out and reads the next one.

=item C<repeats>

MARCXML only: Koha imports the record before it a second time, in its place, and reads the next one.

=item C<ends>

MARCXML only: Koha reads nothing from here on. It happens when the first record is bad, or a record has no end.

=back

C<notes> lists what is wrong with a record that can be read: C<encoding-flag> (UTF-8 text, and the leader does not say so),
C<encoding-lost> (the same in MARCXML, where Koha loses letters), C<encoding-other> (text that is not UTF-8) and C<record-damaged> (parts of it are lost).

=head1 METHODS

=head2 new

Opens the file and finds out its format. Dies when the file cannot be opened.

=head2 format

C<ISO 2709> or C<MARCXML>.

=head2 next

The next record as a hash reference, or nothing at the end.

=cut
