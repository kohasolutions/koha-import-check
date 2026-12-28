package Koha::Contrib::ImportCheck::Check::Structure;

use strict;
use warnings;

use parent qw( Koha::Contrib::ImportCheck::Check );

my %NOTES = (
    'encoding-flag' => {
        title  => 'UTF-8 text in a record that does not say so',
        effect => 'note',
        koha   => 'Koha reads it well when you choose UTF-8 as the encoding. Other programs may not.',
        advice => 'Choose UTF-8 as the encoding when you import the file.',
    },
    'encoding-other' => {
        title  => 'Text that is not UTF-8',
        effect => 'wrong',
        koha   => 'Imported as UTF-8, the letters that are not plain English are lost.',
        advice => 'Choose the encoding of the file when you import it, for example MARC-8, or convert the file first.',
    },
    'record-damaged' => {
        title  => 'A damaged record',
        effect => 'wrong',
        koha   => 'Koha imports what is left of it, with no message. Items or the title may be lost.',
        advice => 'Export the record again, or repair the file: https://kohasolutions.com/koha-tools/marc-file-checker',
    },
);

sub code  { return 'record-damaged' }
sub title { return $NOTES{'record-damaged'}{title} }

sub record {
    my ( $self, $read ) = @_;
    return map { $self->record_finding( %{ $NOTES{ $_->{code} } }, %{$_} ) } @{ $read->{notes} // [] };
}

1;

__END__

=encoding utf8

=head1 NAME

Koha::Contrib::ImportCheck::Check::Structure - records that can be read, but not whole or not as they say

=head1 DESCRIPTION

Gives C<record-damaged>, C<encoding-flag> and C<encoding-other>, from what the reader noticed.

=head1 METHODS

=head2 code

=head2 title

=head2 record

=cut
