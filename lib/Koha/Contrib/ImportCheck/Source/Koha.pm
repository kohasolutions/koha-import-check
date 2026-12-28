package Koha::Contrib::ImportCheck::Source::Koha;

use strict;
use warnings;

use Carp qw( croak );

my $AT_ONCE = 500;
my $SHORT   = 1000;

my %INTEGER_BYTES = ( tinyint => 1, smallint => 2, mediumint => 3, int => 4, bigint => 8 );

sub new {
    my ($class) = @_;
    eval {
        require C4::Context;
        require C4::Biblio;
        require C4::Circulation;
        require Koha;
        require Koha::Plugins;
        1;
    } or croak 'Koha is not here: ' . _first_line($@);
    my $dbh = eval { C4::Context->dbh } or croak 'Koha has no database here: ' . _first_line($@);

    # From here on the database itself refuses to write anything in this session.
    $dbh->do('SET SESSION TRANSACTION READ ONLY');
    return bless { dbh => $dbh }, $class;
}

sub profile_data {
    my ( $self, %args ) = @_;
    my $structure = C4::Biblio::GetMarcSubfieldStructure( q{}, { unsafe => 1 } );
    my ($type) = @{ $structure->{'biblioitems.itemtype'} // [] };
    return {
        format           => 1,
        koha_version     => Koha::version(),
        marcflavour      => C4::Context->preference('marcflavour'),
        strict_sql_modes => C4::Context->config('strict_sql_modes') ? 1 : 0,
        barcode_filter   => C4::Context->preference('itemBarcodeInputFilter') // q{},
        barcode_plugins  => $self->_has_barcode_plugin ? 1 : 0,
        libraries        => $self->_list('SELECT branchcode FROM branches ORDER BY branchcode'),
        item_types       => $self->_list('SELECT itemtype FROM itemtypes ORDER BY itemtype'),
        item_fields      => $self->_item_fields($structure),
        record_fields    => $self->_record_fields($structure),
        $type ? ( record_item_type => { tag => $type->{tagfield}, subfield => $type->{tagsubfield} } ) : (),
        $args{with_barcodes}
        ? ( barcodes => $self->_list('SELECT barcode FROM items WHERE barcode IS NOT NULL ORDER BY barcode') )
        : (),
    };
}

sub clean_barcode {
    my ( $self, $barcode ) = @_;
    return C4::Circulation::barcodedecode($barcode) // q{};
}

sub existing_barcodes {
    my ( $self, @barcodes ) = @_;
    utf8::upgrade($_) for @barcodes;    # or the database driver sends a letter such as É as one wrong byte
    my @found;
    while ( my @some = splice @barcodes, 0, $AT_ONCE ) {
        my $marks = join ',', ('?') x @some;
        push @found, @{ $self->_list( "SELECT barcode FROM items WHERE barcode IN ($marks)", @some ) };
    }
    return @found;
}

sub _list {
    my ( $self, $sql, @bind ) = @_;
    return $self->{dbh}->selectcol_arrayref( $sql, { RaiseError => 1 }, @bind );
}

sub _has_barcode_plugin {
    return 0 if !C4::Context->config('enable_plugins');
    return scalar grep { $_->can('item_barcode_transform') } Koha::Plugins->new->GetPlugins;
}

sub _columns {
    my ( $self, $table ) = @_;
    return $self->{dbh}->selectall_hashref(
        'SELECT column_name AS name, data_type AS type, column_type AS full_type, is_nullable AS nullable,
                character_maximum_length AS max_length, numeric_precision AS digits, numeric_scale AS decimals
         FROM information_schema.columns WHERE table_schema = DATABASE() AND table_name = ?',
        'name', { RaiseError => 1 }, $table
    );
}

# The short columns of a record. The long ones hold any value, Koha works out cn_sort itself, and it does not fill cn_suffix
# for a new record (AddBiblio reads it under another name).
sub _record_fields {
    my ( $self, $structure ) = @_;
    my %fields;
    for my $table (qw( biblio biblioitems )) {
        my $columns = $self->_columns($table);
        for my $name ( grep { !/\Acn_(?:sort|suffix)\z/ } sort keys %{$columns} ) {
            my $length = $columns->{$name}{max_length};
            my $mapped = $structure->{"$table.$name"} or next;
            next if !defined $length || $length > $SHORT;
            $fields{"$table.$name"} =
                { max_length => $length, from => [ map { "$_->{tagfield} \$$_->{tagsubfield}" } @{$mapped} ] };
        }
    }
    return \%fields;
}

sub _item_fields {
    my ( $self, $structure ) = @_;
    my $columns = $self->_columns('items');
    my %fields;
    for my $name ( sort keys %{$columns} ) {
        my @mapped = @{ $structure->{"items.$name"} // [] } or next;
        my %tags   = map { $_->{tagfield} => 1 } @mapped;
        croak "Koha fills items.$name from more than one MARC field, which is not supported: " . join ', ',
            sort keys %tags
            if keys %tags > 1;
        my $values = $self->_authorised_values( $mapped[0]{authorised_value} );
        $fields{$name} = {
            tag      => $mapped[0]{tagfield},
            subfield => join( q{}, map { $_->{tagsubfield} } @mapped ),
            _type( $columns->{$name} ),
            @{$values} ? ( values => $values ) : (),
        };
    }
    return \%fields;
}

sub _authorised_values {
    my ( $self, $category ) = @_;
    return [] if !$category;
    return $self->_list(
        'SELECT DISTINCT authorised_value FROM authorised_values WHERE category = ? ORDER BY authorised_value',
        $category );
}

sub _type {
    my ($column) = @_;
    my $type     = lc $column->{type};
    my @nullable = ( nullable => $column->{nullable} eq 'YES' ? 1 : 0 );
    return ( type => 'date' ) if $type =~ /\A(?:date|datetime|timestamp)\z/;
    if ( my $bytes = $INTEGER_BYTES{$type} ) {
        my $size = 2**( 8 * $bytes );
        my ( $min, $max ) = $column->{full_type} =~ /unsigned/i ? ( 0, $size - 1 ) : ( -$size / 2, $size / 2 - 1 );
        return ( type => 'integer', min => $min, max => $max, @nullable );
    }
    if ( $type eq 'decimal' ) {
        my $whole = '9' x ( $column->{digits} - $column->{decimals} );
        my $max   = $column->{decimals} ? $whole . q{.} . '9' x $column->{decimals} : $whole;
        return ( type => 'decimal', min => "-$max", max => $max, @nullable );
    }
    return ( type => 'text', defined $column->{max_length} ? ( max_length => $column->{max_length} ) : () );
}

sub _first_line {
    my ($message) = @_;
    ( my $line = "$message" ) =~ s/\n.*//s;
    $line =~ s/ \(\@INC.*| at \S+ line \d+.*//s;
    return $line;
}

1;

__END__

=encoding utf8

=head1 NAME

Koha::Contrib::ImportCheck::Source::Koha - reads what the checks need from the Koha on this server

=head1 SYNOPSIS

    my $source  = Koha::Contrib::ImportCheck::Source::Koha->new;
    my $profile = Koha::Contrib::ImportCheck::Profile->new( $source->profile_data, $source );

=head1 DESCRIPTION

The only file that loads Koha's own code. Run it as the user of the Koha site, through C<koha-shell>. It puts its database
session in read-only mode before anything else, so that the database refuses every change.

=head1 METHODS

=head2 new

Dies when Koha or its database cannot be reached.

=head2 profile_data

    my $data = $source->profile_data( with_barcodes => 0 );

The data of a L<Koha::Contrib::ImportCheck::Profile>. No patron data. Barcodes only when they are asked for.

=head2 clean_barcode

The barcode as Koha's own C<barcodedecode> changes it, with its barcode filter and plugins.

=head2 existing_barcodes

Those of the barcodes that are in Koha, looked up in groups.

=cut
