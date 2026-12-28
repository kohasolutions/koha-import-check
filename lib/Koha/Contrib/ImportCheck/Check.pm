package Koha::Contrib::ImportCheck::Check;

use strict;
use warnings;

use Carp qw( croak );

sub new {
    my ( $class, %args ) = @_;
    croak 'A check needs a profile' unless $args{profile};
    return bless { profile => $args{profile}, replace => $args{replace} ? 1 : 0 }, $class;
}

sub profile { return $_[0]{profile} }
sub replace { return $_[0]{replace} }

sub code  { croak ref( $_[0] ) . ' has no code' }
sub title { croak ref( $_[0] ) . ' has no title' }

sub prepare { return }
sub record  { return }
sub item    { return }

sub finding {
    my ( $self, $column, $value, %args ) = @_;
    my $field = $self->profile->item_field($column);
    return $self->record_finding(
        column => $column,
        field  => "$field->{tag} \$$field->{subfield}",
        value  => $value,
        %args,
    );
}

sub record_finding {
    my ( $self, %args ) = @_;
    return { code => $self->code, title => $self->title, %args };
}

1;

__END__

=encoding utf8

=head1 NAME

Koha::Contrib::ImportCheck::Check - the base class of every check

=head1 DESCRIPTION

A check looks at one record, or one item, at a time and returns what is wrong with it. A new check is one class in
F<lib/Koha/Contrib/ImportCheck/Check/> with C<code>, C<title> and C<record> or C<item>, and its name in the list in
L<Koha::Contrib::ImportCheck>.

=head1 METHODS

=head2 new

    My::Check->new( profile => $profile, replace => 0 )

C<replace> is true when Koha is told to replace items it has already.

=head2 profile

=head2 replace

=head2 code

A short name that does not change, for scripts that read the report.

=head2 title

The problem in a few words.

=head2 prepare

    $check->prepare(@items);

Called with the items of the next records before they are looked at, to look something up for all of them at once.

=head2 record

    my @findings = $check->record($read);

Takes what L<Koha::Contrib::ImportCheck::Reader/next> gave back.

=head2 item

    my @findings = $check->item( { homebranch => 'CPL', barcode => '1001' }, { number => 1, record_item_type => 'BK' } );

Takes the values of one item by column name, as Koha would fill them, and what it needs to know of the record.

=head2 finding

    $self->finding( $column, $value, effect => 'stops', koha => '...', advice => '...' )

One finding about an item. C<effect> is C<stops>, C<skipped>, C<wrong> or C<note>; C<koha> says what Koha does, C<advice>
what to do.

=head2 record_finding

    $self->record_finding( field => '245 $a', effect => 'wrong', koha => '...', advice => '...' )

One finding about the record.

=cut
