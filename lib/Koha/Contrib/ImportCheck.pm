package Koha::Contrib::ImportCheck;

use strict;
use warnings;

use Carp qw( croak );

use Koha::Contrib::ImportCheck::Check::Barcode;
use Koha::Contrib::ImportCheck::Check::DateUnreadable;
use Koha::Contrib::ImportCheck::Check::ItemType;
use Koha::Contrib::ImportCheck::Check::LibraryMissing;
use Koha::Contrib::ImportCheck::Check::LibraryUnknown;
use Koha::Contrib::ImportCheck::Check::NumberUnreadable;
use Koha::Contrib::ImportCheck::Check::RecordValueTooLong;
use Koha::Contrib::ImportCheck::Check::Structure;
use Koha::Contrib::ImportCheck::Check::Title;
use Koha::Contrib::ImportCheck::Check::ValueNotAuthorised;
use Koha::Contrib::ImportCheck::Check::ValueTooLong;
use Koha::Contrib::ImportCheck::Reader;
use Koha::Contrib::ImportCheck::Report;

our $VERSION = '0.001';

my @CHECKS = map { "Koha::Contrib::ImportCheck::Check::$_" } qw(
    Structure Title RecordValueTooLong LibraryUnknown LibraryMissing Barcode ItemType ValueTooLong DateUnreadable NumberUnreadable
    ValueNotAuthorised
);

# Koha removes these from an item before it saves it.
my %NOT_IMPORTED = map { $_ => 1 } qw( itemnumber onloan );

my $AT_ONCE = 200;

sub new {
    my ( $class, %args ) = @_;
    my $profile = $args{profile} or croak 'A profile is needed';
    my $items   = $args{items} // 'add';
    croak "items is add or replace, not \"$items\"" if $items ne 'add' && $items ne 'replace';
    return bless { profile => $profile, replace => $items eq 'replace' ? 1 : 0 }, $class;
}

sub check_file {
    my ( $self, $path ) = @_;
    my $reader = Koha::Contrib::ImportCheck::Reader->new($path);
    my $report = Koha::Contrib::ImportCheck::Report->new( file => $path, format => $reader->format );
    $report->add_limit($_) for $self->{profile}->limits;
    $report->add_limit(
              'Which records are in Koha already. With "replace", Koha leaves out the items of every record that'
            . ' matches none in Koha, and does not count them.' )
        if $self->{replace};
    my @checks = map { $_->new( profile => $self->{profile}, replace => $self->{replace} ) } @CHECKS;
    while ( my @reads = $self->_some($reader) ) {
        my @items = map { @{ $_->{items} } } @reads;
        $_->prepare(@items) for @checks;
        $self->_judge( $report, \@checks, $_ ) for @reads;
    }
    return $report;
}

# Some records at a time, so that a check can look up all their barcodes at once.
sub _some {
    my ( $self, $reader ) = @_;
    my @reads;
    while ( @reads < $AT_ONCE ) {
        my $read = $reader->next or last;
        $read->{items} =
            [ map { $self->_item($_) } $read->{record} ? $read->{record}->field( $self->{profile}->item_tag ) : () ];
        push @reads, $read;
    }
    return @reads;
}

sub _judge {
    my ( $self, $report, $checks, $read ) = @_;
    $report->count_record;
    my %where = ( record => $read->{number} );
    if ( !$read->{record} ) {
        $report->add( { %where, _unreadable($read) } );
        return;
    }
    $where{title_of_record} = $read->{record}->subfield( '245', 'a' );
    $read->{values} = $self->_record_values( $read->{record} );
    my $context = { number => $read->{number}, record_item_type => $self->_record_item_type( $read->{record} ) };
    my @of_items;
    $read->{saved_items} = 0;
    for my $item ( @{ $read->{items} } ) {
        $report->count_item;
        $where{item}++;
        my @found = map { $_->item( $item, $context ) } @{$checks};

        # Koha never saves an item it leaves out, so nothing else about it matters.
        my @left_out = grep { $_->{effect} eq 'skipped' } @found;
        $read->{saved_items}++ if !@left_out;
        push @of_items, map { +{ %where, %{$_} } } @left_out ? @left_out : @found;
    }
    delete $where{item};
    $report->add( { %where, %{$_} } ) for map { $_->record($read) } @{$checks};
    $report->add($_) for @of_items;
    return;
}

sub _record_values {
    my ( $self, $record ) = @_;
    my $fields = $self->{profile}->record_fields;
    my %values;
    for my $column ( keys %{$fields} ) {
        my @found;
        for my $from ( @{ $fields->{$column}{from} } ) {
            my ( $tag, $subfield ) = $from =~ /\A(...) .(.)\z/;
            push @found, map { $_->is_control_field ? $_->data : $_->subfield($subfield) } $record->field($tag);
        }
        my $value = _joined(@found);
        $values{$column} = $value if defined $value;
    }
    return \%values;
}

sub _record_item_type {
    my ( $self, $record ) = @_;
    my $from = $self->{profile}->record_item_type or return;
    return _joined( map { $_->subfield( $from->{subfield} ) } $record->field( $from->{tag} ) );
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
sub _joined {
    my (@values) = @_;
    my %seen;
    my $value = join ' | ', grep { $_ && !$seen{$_}++ } map { tr/\x00-\x08\x0B\x0C\x0E-\x1F//dr } @values;
    return $value eq q{} ? undef : $value;
}

sub _item {
    my ( $self, $field ) = @_;
    my %item;
    for my $column ( grep { !$NOT_IMPORTED{$_} } $self->{profile}->item_columns ) {
        my $value = _joined( map { $field->subfield($_) } split //, $self->{profile}->item_field($column)->{subfield} );
        $item{$column} = $value if defined $value;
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

    Koha::Contrib::ImportCheck->new( profile => $profile, items => 'add' )

C<items> is what you choose in Koha for items: C<add> (the default) or C<replace>.

=head2 check_file

Reads the whole file and returns a L<Koha::Contrib::ImportCheck::Report>. Dies when the file cannot be opened.

=head1 LICENSE

GPL-3.0-or-later, the licence of Koha.

=cut
