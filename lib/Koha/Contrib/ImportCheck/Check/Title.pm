package Koha::Contrib::ImportCheck::Check::Title;

use strict;
use warnings;

use parent qw( Koha::Contrib::ImportCheck::Check );

sub code  { return 'title-missing' }
sub title { return 'A record without a title' }

sub record {
    my ( $self, $read ) = @_;
    return if grep { defined && /\S/ } map { $_->subfield('a') } $read->{record}->field('245');
    return $self->record_finding(
        field  => '245 $a',
        effect => 'wrong',
        koha   => 'Koha saves the record with no title, with no message.',
        advice => 'Put the title in 245 $a.',
    );
}

1;

__END__

=encoding utf8

=head1 NAME

Koha::Contrib::ImportCheck::Check::Title - records without 245 $a

=head1 DESCRIPTION

Koha accepts such a record and says nothing.

=head1 METHODS

=head2 code

=head2 title

=head2 record

=cut
