package Koha::Contrib::ImportCheck::Profile;

use strict;
use warnings;

use Carp     qw( croak );
use JSON::PP qw();

use Koha::Contrib::ImportCheck::Util qw( db_key );

our $FORMAT = 1;

sub new {
    my ( $class, $data ) = @_;

    croak 'The profile is not a JSON object' unless ref $data eq 'HASH';
    my $format = $data->{format} // 'none';
    croak "This profile has format $format; this version reads format $FORMAT" unless $format eq $FORMAT;
    my $flavour = $data->{marcflavour} // 'none';
    croak "Only MARC21 is supported, and this Koha uses $flavour" unless $flavour eq 'MARC21';
    croak 'The profile lists no libraries' unless ref $data->{libraries} eq 'ARRAY'  && @{ $data->{libraries} };
    croak 'The profile has no item fields' unless ref $data->{item_fields} eq 'HASH' && %{ $data->{item_fields} };

    my %tags;
    for my $column ( sort keys %{ $data->{item_fields} } ) {
        my $field = $data->{item_fields}{$column};
        croak "The profile does not say which MARC subfield fills $column"
            unless ref $field eq 'HASH'
            && ( $field->{tag}      // q{} ) =~ /\A[0-9A-Za-z]{3}\z/
            && ( $field->{subfield} // q{} ) =~ /\A[0-9A-Za-z]\z/;
        croak "The length of $column in the profile is not a number"
            if defined $field->{max_length} && $field->{max_length} !~ /\A[1-9][0-9]*\z/;
        $tags{ $field->{tag} } = 1;
    }
    croak 'The item fields of the profile are in more than one MARC field: ' . join ', ', sort keys %tags
        if keys %tags > 1;

    my %libraries = map { db_key($_) => 1 } @{ $data->{libraries} };
    my @columns   = sort keys %{ $data->{item_fields} };
    return bless { data => $data, libraries => \%libraries, item_tag => ( keys %tags )[0], item_columns => \@columns },
        $class;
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

sub is_strict    { return $_[0]{data}{strict_sql_modes} ? 1 : 0 }
sub koha_version { return $_[0]{data}{koha_version} }
sub item_tag     { return $_[0]{item_tag} }
sub item_columns { return @{ $_[0]{item_columns} } }

sub item_field {
    my ( $self, $column ) = @_;
    return $self->{data}{item_fields}{$column};
}

sub has_library {
    my ( $self, $code ) = @_;
    return exists $self->{libraries}{ db_key($code) };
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
      "libraries": ["CPL", "MPL"],
      "item_fields": {
        "homebranch": { "tag": "952", "subfield": "a", "max_length": 10 }
      }
    }

C<item_fields> names the MARC subfield that fills each column of Koha's C<items> table, and how many characters the
column holds. C<strict_sql_modes> is the setting of the same name in F<koha-conf.xml>.

=head1 METHODS

=head2 new

Takes the decoded data. Dies with a readable message when something is missing or wrong.

=head2 load

Reads a JSON file and calls C<new>.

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

=cut
