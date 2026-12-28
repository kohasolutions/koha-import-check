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

sub new {
    my ( $class, %args ) = @_;
    return
        bless { file => $args{file}, format => $args{format}, records => 0, items => 0, findings => [], limits => [] },
        $class;
}

sub count_record { $_[0]{records}++; return }
sub count_item   { $_[0]{items}++;   return }
sub findings     { return @{ $_[0]{findings} } }

sub add {
    my ( $self, $finding ) = @_;
    croak "Unknown effect $finding->{effect}" unless $HEADING{ $finding->{effect} };
    push @{ $self->{findings} }, $finding;
    return;
}

sub add_limit { push @{ $_[0]{limits} }, $_[1]; return }

sub exit_code {
    my ($self) = @_;
    my $worst = 0;
    for my $finding ( $self->findings ) {
        $worst = $EXIT{ $finding->{effect} } if $EXIT{ $finding->{effect} } > $worst;
    }
    return $worst;
}

sub first_stop {
    my ($self)  = @_;
    my ($first) = sort { $a <=> $b } map { $_->{record} } grep { $_->{effect} eq 'stops' } $self->findings;
    return $first;
}

# One entry for each problem and value: a wrong library code in 5,000 items is one line with a count.
sub _groups {
    my ( $self, $effect ) = @_;
    my ( %group, @order );
    for my $finding ( grep { $_->{effect} eq $effect } $self->findings ) {
        my $key = join "\0", $finding->{code}, $finding->{field} // q{}, db_key( $finding->{value} // q{} );
        push @order, $group{$key} = { %{$finding}, records => [] } unless $group{$key};
        push @{ $group{$key}{records} }, $finding->{record};
    }
    return @order;
}

sub as_text {
    my ($self) = @_;
    my @lines  = sprintf '%s: %s, %s, %s.', $self->{file}, $self->{format}, _many( $self->{records}, 'record' ),
        _many( $self->{items}, 'item' );
    if ( my $stop = $self->first_stop ) {
        push @lines, "Koha's import would stop at record $stop. Nothing from there on would be imported.";
    }
    elsif ( !$self->findings ) {
        push @lines, 'No problems found.';
    }
    for my $effect (@EFFECTS) {
        my @problems = _problems( $self->_groups($effect) ) or next;
        push @lines, q{}, $HEADING{$effect}, map { _entry($_) } @problems;
    }
    push @lines, q{}, 'NOT CHECKED', map { "  $_" } @{ $self->{limits} } if @{ $self->{limits} };
    return join( "\n", @lines ) . "\n";
}

# Values with the same problem and the same advice are listed together.
sub _problems {
    my (@groups) = @_;
    my ( %problem, %count, @order );
    for my $group (@groups) {
        my $name = $group->{title} . ( defined $group->{field} ? " ($group->{field})" : q{} );
        my $key  = join "\0", $name, $group->{koha}, $group->{advice};
        next if ++$count{$name} > $VALUES;
        push @order, $problem{$key} = { %{$group}, name => $name, groups => [] } unless $problem{$key};
        push @{ $problem{$key}{groups} }, $group;
    }
    my %last = map { $_->{name} => $_ } @order;
    $last{$_}{more} = $count{$_} - $VALUES for grep { $count{$_} > $VALUES } keys %count;
    return @order;
}

sub _entry {
    my ($problem) = @_;
    my @found = map { ( defined $_->{value} ? _shown( $_->{value} ) . q{ in } : 'In ' ) . _where( $_->{records} ) }
        @{ $problem->{groups} };
    push @found, _many( $problem->{more}, 'more value' ) . '; --format csv lists them all' if $problem->{more};
    return (
        "  $problem->{name}",
        ( map { "    $_" } @found ),
        "    Koha:  $problem->{koha}",
        "    To do: $problem->{advice}"
    );
}

sub as_json {
    my ($self) = @_;
    return JSON::PP->new->canonical->pretty->encode(
        {
            file      => $self->{file},
            format    => $self->{format},
            records   => $self->{records},
            items     => $self->{items},
            stops_at  => $self->first_stop,
            exit_code => $self->exit_code,
            limits    => $self->{limits},
            findings  => $self->{findings},
        }
    );
}

sub as_csv {
    my ($self)  = @_;
    my $csv     = Text::CSV->new( { binary => 1, eol => "\n" } );
    my @columns = qw( effect code record item title_of_record field value koha advice );
    my $out     = q{};
    for my $row (
        \@columns,
        map {
            my $f = $_;
            [ map { _cell( $f->{$_} ) } @columns ]
        } $self->findings
        )
    {
        $csv->combine( @{$row} ) or croak 'Cannot write the CSV: ' . $csv->error_diag;
        $out .= $csv->string;
    }
    return $out;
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
    my ($records) = @_;
    my %seen;
    my @records = grep { !$seen{$_}++ } @{$records};
    my $more    = @records - $EXAMPLES;
    my $list    = join ', ', $more > 0 ? @records[ 0 .. $EXAMPLES - 1 ] : @records;
    my $times   = @{$records} > @records ? ' (' . @{$records} . ' times)' : q{};
    return ( @records == 1 ? 'record ' : 'records ' ) . $list . ( $more > 0 ? " and $more more" : q{} ) . $times;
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

=head2 as_text

For people: the worst first, one entry for each problem and value.

=head2 as_json

For scripts, as text that is not encoded yet.

=head2 as_csv

One row for each finding, for a spreadsheet, as text that is not encoded yet.

=cut
