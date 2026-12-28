use strict;
use warnings;

use ExtUtils::MakeMaker;

WriteMakefile(
    NAME             => 'Koha::Contrib::ImportCheck',
    DISTNAME         => 'Koha-Contrib-ImportCheck',
    AUTHOR           => 'Babar Junaid',
    ABSTRACT         => 'Check a MARC file against your own Koha before you import it',
    VERSION_FROM     => 'lib/Koha/Contrib/ImportCheck.pm',
    LICENSE          => 'gpl_3',
    MIN_PERL_VERSION => '5.024',
    EXE_FILES        => ['bin/koha-import-check'],
    PREREQ_PM        => {
        'JSON::PP'         => 0,
        'MARC::File::XML'  => '1.0.1',
        'MARC::Record'     => '2.0.6',
        'Text::CSV'        => 0,
        'Unicode::Collate' => 0,
    },
    TEST_REQUIRES => { 'Test::More' => '0.98', 'Test::Pod' => 0 },
    test          => { TESTS        => 't/*.t' },
    META_MERGE    => {
        'meta-spec' => { version => 2 },
        resources   => {
            homepage   => 'https://github.com/kohasolutions/koha-import-check',
            bugtracker => { web => 'https://github.com/kohasolutions/koha-import-check/issues' },
            repository => {
                type => 'git',
                url  => 'https://github.com/kohasolutions/koha-import-check.git',
                web  => 'https://github.com/kohasolutions/koha-import-check',
            },
        },
    },
);
