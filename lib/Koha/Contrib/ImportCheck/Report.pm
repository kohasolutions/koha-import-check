package Koha::Contrib::ImportCheck::Report;

use strict;
use warnings;

use Carp     qw( croak );
use JSON::PP qw();
use Text::CSV;

use Koha::Contrib::ImportCheck::Util qw( db_key );

my @EFFECTS = qw( stops skipped wrong note );
my %HEADING = (
    stops   => 'STOPS THE IMPORT',
    skipped => 'LEFT OUT',
    wrong   => 'WRONG DATA',
    note    => 'GOOD TO KNOW',
);
my %EXIT     = ( stops => 2, skipped => 2, wrong => 1, note => 0 );
my $EXAMPLES = 5;
my $VALUES   = 20;

# What a finding holds. In a large file the same few sentences come back many times, so each text is kept once and a finding is a
# short string of numbers. A finding as a hash took ten times the memory.
my @KEYS    = qw( effect code title column field value koha advice title_of_record record item );
my %IS_KEY  = map { $_ => 1 } @KEYS;
my %FORMAT  = ( text => \&_write_text, json => \&_write_json, csv => \&_write_csv );
my $NO_KEY  = 0;
my $NO_TEXT = 1;

sub new {
    my ( $class, %args ) = @_;
    return bless {
        file     => $args{file},
        format   => $args{format},
        records  => 0,
        items    => 0,
        packed   => [],
        texts    => [ undef, undef ],    # the places of $NO_KEY and $NO_TEXT
        place_of => {},
        limits   => [],
        exit     => 0,
    }, $class;
}

sub count_record { $_[0]{records}++; return }
sub count_item   { $_[0]{items}++;   return }

sub findings {
    my ($self) = @_;
    return map { $self->_unpacked($_) } @{ $self->{packed} };
}

sub add {
    my ( $self, $finding ) = @_;
    my $effect = $finding->{effect};
    croak "Unknown effect $effect" unless $HEADING{$effect};
    for my $key ( keys %{$finding} ) { croak "Unknown key $key" unless $IS_KEY{$key} }
    push @{ $self->{packed} },
        pack 'w*', map { exists $finding->{$_} ? $self->_place( $finding->{$_} ) : $NO_KEY } @KEYS;
    $self->{exit} = $EXIT{$effect} if $EXIT{$effect} > $self->{exit};
    my $record = $finding->{record};
    $self->{first_stop} = $record if $effect eq 'stops' && $record < ( $self->{first_stop} // $record + 1 );
    return;
}

sub _place {
    my ( $self, $text ) = @_;
    return $NO_TEXT if !defined $text;
    return $self->{place_of}{$text} //= push( @{ $self->{texts} }, $text ) - 1;
}

sub _unpacked {
    my ( $self, $packed ) = @_;
    my @places = unpack 'w*', $packed;
    return { map { $KEYS[$_] => $self->{texts}[ $places[$_] ] } grep { $places[$_] != $NO_KEY } 0 .. $#KEYS };
}

sub add_limit { push @{ $_[0]{limits} }, $_[1]; return }

sub exit_code  { return $_[0]{exit} }
sub first_stop { return $_[0]{first_stop} }

sub write_to {
    my ( $self, $format, $write ) = @_;
    my $how = $FORMAT{$format} or croak "Unknown format $format";
    $self->$how($write);
    return;
}

sub as_text { return $_[0]->_whole('text') }
sub as_json { return $_[0]->_whole('json') }
sub as_csv  { return $_[0]->_whole('csv') }

sub _whole {
    my ( $self, $format ) = @_;
    my $whole = q{};
    $self->write_to( $format, sub { $whole .= $_[0] } );
    return $whole;
}

sub _write_text {
    my ( $self, $write ) = @_;
    my @lines = sprintf '%s: %s, %s, %s.', $self->{file}, $self->{format}, _many( $self->{records}, 'record' ),
        _many( $self->{items}, 'item' );
    if ( my $stop = $self->first_stop ) {
        push @lines, "Koha's import would stop at record $stop. Nothing from there on would be imported.";
    }
    elsif ( !@{ $self->{packed} } ) {
        push @lines, 'No problems found.';
    }
    my $problems = $self->_problems;
    for my $effect ( grep { $problems->{$_} } @EFFECTS ) {
        push @lines, q{}, $HEADING{$effect}, map { _entry($_) } @{ $problems->{$effect} };
    }
    push @lines, q{}, 'NOT CHECKED', map { "  $_" } @{ $self->{limits} } if @{ $self->{limits} };
    $write->( join( "\n", @lines ) . "\n" );
    return;
}

# One entry for each problem and value: a wrong library code in 5,000 items is one line with a count. Values with the same problem
# and the same advice are listed together. Of the values that are not shown only the number is kept.
sub _problems {
    my ($self) = @_;
    my ( %group, %count, %problem, %last, %of_effect );
    for my $packed ( @{ $self->{packed} } ) {
        my $finding = $self->_unpacked($packed);
        my $name    = $finding->{title} . ( defined $finding->{field} ? " ($finding->{field})" : q{} );
        my $scope   = "$finding->{effect}\0$name";
        my $key     = join "\0", $scope, $finding->{code}, db_key( $finding->{value} // q{} );
        if ( !exists $group{$key} ) {
            $group{$key} = undef;
            next if ++$count{$scope} > $VALUES;
            my $same = join "\0", $scope, $finding->{koha}, $finding->{advice};
            if ( !$problem{$same} ) {
                $problem{$same} = { %{$finding}, name => $name, groups => [] };
                push @{ $of_effect{ $finding->{effect} } }, $problem{$same};
            }
            $last{$scope} = $problem{$same};
            push @{ $problem{$same}{groups} }, $group{$key} = { value => $finding->{value}, times => 0, records => 0 };
        }
        _count( $group{$key}, $finding->{record} ) if $group{$key};
    }
    $last{$_}{more} = $count{$_} - $VALUES for grep { $count{$_} > $VALUES } keys %count;
    return \%of_effect;
}

# Findings come in the order of the file, so a record that is not the last one is a new one.
sub _count {
    my ( $group, $record ) = @_;
    $group->{times}++;
    return if defined $group->{last} && $group->{last} == $record;
    $group->{last} = $record;
    push @{ $group->{examples} }, $record if $group->{records}++ < $EXAMPLES;
    return;
}

sub _entry {
    my ($problem) = @_;
    my @found =
        map { ( defined $_->{value} ? _shown( $_->{value} ) . q{ in } : 'In ' ) . _where($_) } @{ $problem->{groups} };
    push @found, _many( $problem->{more}, 'more value' ) . '; --format csv lists them all' if $problem->{more};
    return (
        "  $problem->{name}",
        ( map { "    $_" } @found ),
        "    Koha:  $problem->{koha}",
        "    To do: $problem->{advice}"
    );
}

# One finding on each line, so that a large report is never in memory whole.
sub _write_json {
    my ( $self, $write ) = @_;
    my $json  = JSON::PP->new->canonical;
    my $about = $json->pretty->encode(
        {
            file      => $self->{file},
            format    => $self->{format},
            records   => $self->{records},
            items     => $self->{items},
            stops_at  => $self->first_stop,
            exit_code => $self->exit_code,
            limits    => $self->{limits},
        }
    );
    $about =~ s/\n\}\n\z//;
    $write->("$about,\n   \"findings\" : [");
    $json->pretty(0);
    my $between = "\n      ";
    for my $packed ( @{ $self->{packed} } ) {
        my $finding = $self->_unpacked($packed);
        for my $key ( grep { exists $finding->{$_} } qw( record item ) ) {
            $finding->{$key} += 0;
        }
        $write->( $between . $json->encode($finding) );
        $between = ",\n      ";
    }
    $write->("\n   ]\n}\n");
    return;
}

sub _write_csv {
    my ( $self, $write ) = @_;
    my $csv     = Text::CSV->new( { binary => 1, eol => "\n" } );
    my @columns = qw( effect code record item title_of_record field value koha advice );
    my $row     = sub {
        $csv->combine(@_) or croak 'Cannot write the CSV: ' . $csv->error_diag;
        $write->( $csv->string );
    };
    $row->(@columns);
    for my $packed ( @{ $self->{packed} } ) {
        my $finding = $self->_unpacked($packed);
        $row->( map { _cell( $finding->{$_} ) } @columns );
    }
    return;
}

# A value that a spreadsheet would run as a formula is written as text.
sub _cell {
    my ($value) = @_;
    return defined $value && $value =~ /\A[=+\-@\t\r]/ ? "'$value" : $value;
}

sub _many {
    my ( $count, $word ) = @_;
    return "$count $word" . ( $count == 1 ? q{} : 's' );
}

# Control characters of a damaged file must not reach the terminal.
sub _shown {
    my ($value) = @_;
    $value =~ s/\p{Cc}/?/g;
    return length $value > 80 ? substr( $value, 0, 77 ) . '...' : "\"$value\"";
}

sub _where {
    my ($group) = @_;
    my $more    = $group->{records} - @{ $group->{examples} };
    my $times   = $group->{times} > $group->{records} ? " ($group->{times} times)" : q{};
    return
          ( $group->{records} == 1 ? 'record ' : 'records ' )
        . join( ', ', @{ $group->{examples} } )
        . ( $more > 0 ? " and $more more" : q{} )
        . $times;
}

1;

__END__

=encoding utf8

=head1 NAME

Koha::Contrib::ImportCheck::Report - what was found, as text, JSON or CSV

=head1 METHODS

=head2 new

    Koha::Contrib::ImportCheck::Report->new( file => 'books.mrc', format => 'ISO 2709' )

=head2 count_record

=head2 count_item

=head2 add

Adds one finding (see L<Koha::Contrib::ImportCheck::Check/finding>) with its C<record> number, C<item> number and C<title_of_record>.

=head2 add_limit

One sentence on something that could not be checked.

=head2 findings

Every finding, in the order of the file.

=head2 first_stop

The number of the first record at which the import would stop, or nothing.

=head2 exit_code

0: nothing, or only notes. 1: some data would be wrong. 2: the import would stop or leave something out.

=head2 write_to

    $report->write_to( 'csv', sub { print encode( 'UTF-8', $_[0] ) } );

Gives the report (C<text>, C<json> or C<csv>) to your code a piece at a time, as text that is not encoded yet. For a large file: the
whole report is never in memory.

=head2 as_text

For people: the worst first, one entry for each problem and value.

=head2 as_json

For scripts, as text that is not encoded yet. Each finding is on a line of its own.

=head2 as_csv

One row for each finding, for a spreadsheet, as text that is not encoded yet.

=cut
