package Koha::Contrib::ImportCheck::Profile;

use strict;
use warnings;

use Carp     qw( croak );
use JSON::PP qw();

use Koha::Contrib::ImportCheck::Util qw( db_key );

our $FORMAT = 1;

my %TYPES = map { $_ => 1 } qw( text date integer decimal );

sub new {
    my ( $class, $data, $source ) = @_;

    croak 'The profile is not a JSON object' unless ref $data eq 'HASH';
    my $format = $data->{format} // 'none';
    croak "This profile has format $format; this version reads format $FORMAT" unless $format eq $FORMAT;
    my $flavour = $data->{marcflavour} // 'none';
    croak "Only MARC21 is supported, and this Koha uses $flavour" unless $flavour eq 'MARC21';
    croak 'The profile lists no libraries'  unless ref $data->{libraries} eq 'ARRAY'  && @{ $data->{libraries} };
    croak 'The profile lists no item types' unless ref $data->{item_types} eq 'ARRAY' && @{ $data->{item_types} };
    croak 'The profile has no item fields'  unless ref $data->{item_fields} eq 'HASH' && %{ $data->{item_fields} };
    croak 'The barcodes in the profile are not a list' if defined $data->{barcodes} && ref $data->{barcodes} ne 'ARRAY';

    for my $column ( sort keys %{ $data->{record_fields} // {} } ) {
        my $field = $data->{record_fields}{$column};
        croak "The record field $column in the profile is not complete"
            unless ref $field eq 'HASH'
            && ( $field->{max_length} // q{} ) =~ /\A[1-9][0-9]*\z/
            && ref $field->{from} eq 'ARRAY'
            && !grep { !/\A[0-9A-Za-z]{3} [\$][0-9A-Za-z]\z/ } @{ $field->{from} };
    }

    my ( %tags, %values );
    for my $column ( sort keys %{ $data->{item_fields} } ) {
        my $field = $data->{item_fields}{$column};
        _check_field( $column, $field );
        $tags{ $field->{tag} } = 1;
        $values{$column} = _set( $field->{values} ) if @{ $field->{values} // [] };
    }
    croak 'The item fields of the profile are in more than one MARC field: ' . join ', ', sort keys %tags
        if keys %tags > 1;

    my @columns = sort keys %{ $data->{item_fields} };
    return bless {
        data         => $data,
        source       => $source,
        libraries    => _set( $data->{libraries} ),
        item_types   => _set( $data->{item_types} ),
        values       => \%values,
        barcodes     => $data->{barcodes} ? _set( $data->{barcodes} ) : undef,
        item_tag     => ( keys %tags )[0],
        item_columns => \@columns,
    }, $class;
}

sub _set {
    my ($list) = @_;
    return { map { db_key($_) => 1 } @{$list} };
}

sub _check_field {
    my ( $column, $field ) = @_;
    croak "The profile does not say which MARC subfield fills $column"
        unless ref $field eq 'HASH'
        && ( $field->{tag}      // q{} ) =~ /\A[0-9A-Za-z]{3}\z/
        && ( $field->{subfield} // q{} ) =~ /\A[0-9A-Za-z]+\z/;
    croak "The length of $column in the profile is not a number"
        if defined $field->{max_length} && $field->{max_length} !~ /\A[1-9][0-9]*\z/;
    croak "The type of $column in the profile is not known: $field->{type}"
        if defined $field->{type} && !$TYPES{ $field->{type} };
    croak "The profile does not say how big $column can be"
        if ( $field->{type} // q{} ) =~ /\A(?:integer|decimal)\z/
        && grep { ( $field->{$_} // q{} ) !~ /\A-?[0-9]+(?:[.][0-9]+)?\z/ } qw( min max );
    croak "The values of $column in the profile are not a list"
        if defined $field->{values} && ref $field->{values} ne 'ARRAY';
    return;
}

sub load {
    my ( $class, $path ) = @_;
    open my $fh, '<:raw', $path or croak "Cannot open the profile $path: $!";
    my $text = do { local $/ = undef; <$fh> };
    close $fh or croak "Cannot read the profile $path: $!";
    my $data = eval { JSON::PP->new->utf8->decode($text) };
    croak "The profile $path is not valid JSON" unless defined $data;
    return $class->new($data);
}

sub save {
    my ( $self, $path ) = @_;
    open my $fh, '>:raw', $path or croak "Cannot write the profile $path: $!";
    print {$fh} JSON::PP->new->utf8->canonical->pretty->encode( $self->{data} );
    close $fh or croak "Cannot write the profile $path: $!";
    return;
}

sub is_strict    { return $_[0]{data}{strict_sql_modes} ? 1 : 0 }
sub koha_version { return $_[0]{data}{koha_version} }
sub item_tag     { return $_[0]{item_tag} }
sub item_columns { return @{ $_[0]{item_columns} } }

sub item_field {
    my ( $self, $column ) = @_;
    return $self->{data}{item_fields}{$column};
}

sub record_fields { return $_[0]{data}{record_fields} // {} }

sub record_item_type { return $_[0]{data}{record_item_type} }

sub has_library {
    my ( $self, $code ) = @_;
    return exists $self->{libraries}{ db_key($code) };
}

sub has_item_type {
    my ( $self, $code ) = @_;
    return exists $self->{item_types}{ db_key($code) };
}

sub allows_value {
    my ( $self, $column, $value ) = @_;
    my $values = $self->{values}{$column} or return 1;
    return exists $values->{ db_key($value) };
}

sub clean_barcode {
    my ( $self, $barcode ) = @_;
    return $self->{source}->clean_barcode($barcode) if $self->{source};
    $barcode =~ s/\A\s+|\s+\z//g;
    $barcode =~ s/\s//g if ( $self->{data}{barcode_filter} // q{} ) eq 'whitespace';
    return $barcode;
}

sub existing_barcodes {
    my ( $self, @barcodes ) = @_;
    return map { db_key($_) } $self->{source}->existing_barcodes(@barcodes) if $self->{source};
    my $known = $self->{barcodes} or return;
    return grep { exists $known->{$_} } map { db_key($_) } @barcodes;
}

sub limits {
    my ($self) = @_;
    return if $self->{source};
    my @limits;
    push @limits, 'Barcodes that are in Koha already: this profile has no barcodes.' unless $self->{barcodes};
    my $filter = $self->{data}{barcode_filter} // q{};
    push @limits, "Barcodes as Koha changes them: its barcode filter \"$filter\" works only on the Koha server."
        if $filter ne q{} && $filter ne 'whitespace';
    push @limits, 'Barcodes as Koha changes them: it has a plugin for that, which works only on the Koha server.'
        if $self->{data}{barcode_plugins};
    return @limits;
}

1;

__END__

=encoding utf8

=head1 NAME

Koha::Contrib::ImportCheck::Profile - what one library's Koha holds, as far as an import depends on it

=head1 SYNOPSIS

    my $profile = Koha::Contrib::ImportCheck::Profile->load('library.json');
    $profile->has_library('CPL');

=head1 DESCRIPTION

A profile is a JSON file with no patron data:

    {
      "format": 1,
      "koha_version": "26.11.00.000",
      "marcflavour": "MARC21",
      "strict_sql_modes": 0,
      "barcode_filter": "",
      "libraries": ["CPL", "MPL"],
      "item_types": ["BK", "CF"],
      "record_fields": { "biblioitems.cn_class": { "from": ["942 $h"], "max_length": 30 } },
      "record_item_type": { "tag": "942", "subfield": "c" },
      "item_fields": {
        "homebranch": { "tag": "952", "subfield": "a", "max_length": 10 },
        "itemlost": { "tag": "952", "subfield": "1", "type": "integer", "min": -128, "max": 127, "nullable": false,
                      "values": ["1", "2"] }
      }
    }

C<item_fields> names the MARC subfield that fills each column of Koha's C<items> table, and how many characters the
column holds. C<type> is C<text> (when it is left out), C<date>, C<integer> or C<decimal>; C<values> lists the authorised
values of the column. C<barcodes> may list the barcodes that are in Koha. C<strict_sql_modes> is the setting of the same name in F<koha-conf.xml>.

=head1 METHODS

=head2 new

    Koha::Contrib::ImportCheck::Profile->new( $data, $source )

Takes the decoded data, and on a Koha server the L<Koha::Contrib::ImportCheck::Source::Koha> it came from. Dies with a readable message when something is missing or wrong.

=head2 load

Reads a JSON file and calls C<new>.

=head2 save

    $profile->save('library.json')

=head2 is_strict

True when the database refuses a value that does not fit, instead of changing it.

=head2 koha_version

=head2 item_tag

The MARC field that holds an item, usually 952.

=head2 item_columns

The names of the mapped columns, in alphabetical order.

=head2 item_field

    my $field = $profile->item_field('barcode');    # { tag, subfield, max_length }

=head2 has_library

True when Koha has a library with this code, compared as its database compares.

=head2 record_fields

The short columns of a bibliographic record: how many characters they hold, and the MARC subfields that fill them.

=head2 record_item_type

The MARC subfield with the item type of the whole record, usually 942 $c.

=head2 has_item_type

=head2 allows_value

    $profile->allows_value( 'location', 'CART' )

False when the column has a list of authorised values and this is not one of them.

=head2 clean_barcode

The barcode as Koha changes it before it saves an item.

=head2 existing_barcodes

    my @keys = $profile->existing_barcodes(@barcodes);

Those of the barcodes that are in Koha, as L<Koha::Contrib::ImportCheck::Util/db_key>.

=head2 limits

What cannot be checked with this profile, one sentence each.

=cut
