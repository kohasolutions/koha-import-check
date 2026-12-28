package Koha::Contrib::ImportCheck;

use strict;
use warnings;

use Carp qw( croak );

use Koha::Contrib::ImportCheck::Check::LibraryUnknown;
use Koha::Contrib::ImportCheck::Check::ValueTooLong;
use Koha::Contrib::ImportCheck::Reader;
use Koha::Contrib::ImportCheck::Report;

our $VERSION = '0.001';

my @CHECKS = map { "Koha::Contrib::ImportCheck::Check::$_" } qw( LibraryUnknown ValueTooLong );

sub new {
    my ( $class, %args ) = @_;
    my $profile = $args{profile} or croak 'A profile is needed';
    return bless { profile => $profile, checks => [ map { $_->new( profile => $profile ) } @CHECKS ] }, $class;
}

sub check_file {
    my ( $self, $path ) = @_;
    my $reader = Koha::Contrib::ImportCheck::Reader->new($path);
    my $report = Koha::Contrib::ImportCheck::Report->new( file => $path, format => $reader->format );
    while ( my $read = $reader->next ) {
        $report->count_record;
        my %where = ( record => $read->{number} );
        if ( !$read->{record} ) {
            $report->add( { %where, _unreadable($read) } );
            next;
        }
        $where{title_of_record} = $read->{record}->subfield( '245', 'a' );
        for my $field ( $read->{record}->field( $self->{profile}->item_tag ) ) {
            $report->count_item;
            my $item = $self->_item($field);
            $report->add( { %where, %{$_} } ) for map { $_->item($item) } @{ $self->{checks} };
        }
    }
    return $report;
}

my %UNREADABLE = (
    'leaves-out' => 'Koha leaves the record out.',
    'repeats'    => 'Koha imports the record before it a second time, in its place.',
    'ends'       => 'Koha reads nothing from here on: this record and all after it are left out, with no message.',
);

sub _unreadable {
    my ($read) = @_;
    return (
        effect => 'skipped',
        code   => 'record-unreadable',
        title  => 'A record that cannot be read',
        value  => $read->{error},
        koha   => $UNREADABLE{ $read->{koha} },
        advice => 'Export the record again, or repair the file: https://kohasolutions.com/koha-tools/marc-file-checker',
    );
}

# As C4::Biblio::TransformMarcToKoha: different values of one subfield are joined; an empty one and a 0 are no value.
sub _item {
    my ( $self, $field ) = @_;
    my %item;
    for my $column ( $self->{profile}->item_columns ) {
        my %seen;
        my $value = join ' | ',
            grep { $_ && !$seen{$_}++ } $field->subfield( $self->{profile}->item_field($column)->{subfield} );
        $value =~ s/\A\s+|\s+\z//g if $column eq 'barcode';    # C4::Circulation::barcodedecode
        $item{$column} = $value    if $value ne q{};
    }
    return \%item;
}

1;

__END__

=encoding utf8

=head1 NAME

Koha::Contrib::ImportCheck - check a MARC file against your own Koha before you import it

=head1 SYNOPSIS

    use Koha::Contrib::ImportCheck;
    use Koha::Contrib::ImportCheck::Profile;

    my $profile = Koha::Contrib::ImportCheck::Profile->load('library.json');
    my $report  = Koha::Contrib::ImportCheck->new( profile => $profile )->check_file('books.mrc');
    print $report->as_text;

=head1 DESCRIPTION

Koha's MARC import checks very little. A library code that does not exist stops it halfway, and a value that is too long
is cut with no message. This module reads the same file and says what the import would do. It never writes to Koha.

=head1 METHODS

=head2 new

    Koha::Contrib::ImportCheck->new( profile => $profile )

=head2 check_file

Reads the whole file and returns a L<Koha::Contrib::ImportCheck::Report>. Dies when the file cannot be opened.

=head1 LICENSE

GPL-3.0-or-later, the licence of Koha.

=cut
