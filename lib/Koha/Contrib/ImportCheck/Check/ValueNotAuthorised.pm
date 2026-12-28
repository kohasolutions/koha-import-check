package Koha::Contrib::ImportCheck::Check::ValueNotAuthorised;

use strict;
use warnings;

use parent qw( Koha::Contrib::ImportCheck::Check );

use Koha::Contrib::ImportCheck::Util qw( cut );

sub code  { return 'value-not-authorised' }
sub title { return 'A value that is not in the list of authorised values' }

sub item {
    my ( $self, $item ) = @_;
    my @findings;
    for my $column ( sort keys %{$item} ) {
        my $field = $self->profile->item_field($column);
        my $value = $item->{$column};
        if ( ( $field->{type} // q{} ) eq 'integer' ) {
            next if $value !~ /\A\s*-?[0-9]+\s*\z/;    # text in a number field is another check
            $value += 0;
            next if $value == 0;                       # 0 means "not lost", "not damaged"
        }
        next if $self->profile->allows_value( $column, cut( $value, $field->{max_length} ) );
        push @findings,
            $self->finding(
            $column, $item->{$column},
            effect => 'wrong',
            koha   => "Koha saves it in $column, with no message, and has no description to show for it.",
            advice => 'Add the value in Koha (Administration, then Authorized values), or correct it in the file.',
            );
    }
    return @findings;
}

1;

__END__

=encoding utf8

=head1 NAME

Koha::Contrib::ImportCheck::Check::ValueNotAuthorised - locations, collections and statuses that Koha does not list

=head1 DESCRIPTION

Which columns have a list, and which list, comes from the default MARC framework of the library. A list with no values is
not used.

=head1 METHODS

=head2 code

=head2 title

=head2 item

=cut
