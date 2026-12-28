# Everything here is installed with Koha already: nothing extra goes on a library's server.
requires 'perl', '5.024';
requires 'JSON::PP';
requires 'MARC::Record', '2.0.6';
requires 'Text::CSV';
requires 'Unicode::Collate';
requires 'MARC::File::XML', '1.0.1';

on test => sub {
    requires 'Test::More', '0.98';
    requires 'Test::Pod';
};
