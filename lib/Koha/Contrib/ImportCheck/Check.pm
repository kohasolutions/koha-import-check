package Koha::Contrib::ImportCheck::Check;

use strict;
use warnings;

use Carp qw( croak );

sub new {
    my ( $class, %args ) = @_;
    croak 'A check needs a profile' unless $args{profile};
    return bless { profile => $args{profile} }, $class;
}

sub profile { return $_[0]{profile} }

sub code  { croak ref( $_[0] ) . ' has no code' }
sub title { croak ref( $_[0] ) . ' has no title' }
sub item  { croak ref( $_[0] ) . ' has no item method' }

sub finding {
    my ( $self, $column, $value, %args ) = @_;
    my $field = $self->profile->item_field($column);
    return {
        code   => $self->code,
        title  => $self->title,
        column => $column,
        field  => "$field->{tag} \$$field->{subfield}",
        value  => $value,
        %args,
    };
}

1;

__END__

=encoding utf8

=head1 NAME

Koha::Contrib::ImportCheck::Check - the base class of every check

=head1 DESCRIPTION

A check looks at one item at a time and returns what is wrong with it. A new check is one class in
F<lib/Koha/Contrib/ImportCheck/Check/> with C<code>, C<title> and C<item>, and its name in the list in
L<Koha::Contrib::ImportCheck>.

=head1 METHODS

=head2 new

    My::Check->new( profile => $profile )

=head2 profile

=head2 code

A short name that does not change, for scripts that read the report.

=head2 title

The problem in a few words.

=head2 item

    my @findings = $check->item( { homebranch => 'CPL', barcode => '1001' } );

Takes the values of one item by column name, as Koha would fill them.

=head2 finding

    $self->finding( $column, $value, effect => 'stops', koha => '...', advice => '...' )

One finding. C<effect> is C<stops>, C<skipped>, C<wrong> or C<note>; C<koha> says what Koha does, C<advice> what to do.

=cut
