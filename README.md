# koha-import-check

Check a MARC file against your own Koha before you import it: which records would stop the import, which items would be
left out, and which values Koha would change without a message. It never writes to Koha.

[![Checks](https://github.com/kohasolutions/koha-import-check/actions/workflows/ci.yml/badge.svg)](https://github.com/kohasolutions/koha-import-check/actions/workflows/ci.yml)
[![Latest release](https://img.shields.io/github/v/release/kohasolutions/koha-import-check)](https://github.com/kohasolutions/koha-import-check/releases)
[![Tested on Koha 26.11](https://img.shields.io/badge/tested%20on-Koha%2026.11-2ea44f)](TESTED.md)
[![GPL-3.0-or-later](https://img.shields.io/badge/licence-GPL--3.0--or--later-blue)](LICENSE)

## Why

Koha's MARC import checks very little. One library code that your Koha does not have stops the import at that record: the
records before it are in the catalogue, the rest are not. On a normal installation a barcode that is too long is cut, and
the date 31/12/2020 is saved as 0000-00-00, both with no message. This command tells you before you import.

## Who this is for

- Anyone who imports MARC files (ISO 2709 or MARCXML) into a **MARC21** Koha.
- To run it on the Koha server you need `sudo` there. Nothing else is installed: it uses only what Koha already has.
- With a saved profile it runs on any computer with Perl, without Koha.

## Quick start

These commands run on the Koha server, which is Debian or Ubuntu. Connect to it first, from PowerShell on Windows or from
a Terminal, with your own user name and address:

```bash
ssh you@koha.example.org
```

Then, where `library` is the name of your Koha site:

```bash
curl -fsSL https://github.com/kohasolutions/koha-import-check/archive/refs/tags/v1.0.0.tar.gz | sudo tar xz -C /opt
sudo koha-shell -c "perl /opt/koha-import-check-1.0.0/bin/koha-import-check /tmp/books.mrc" library
```

The file must be readable by the user of the Koha site; `/tmp` works. For the sample file `examples/books.mrc`, with the
sample profile beside it, the report is:

<!-- sample:start -->
```text
examples/books.mrc: ISO 2709, 5 records, 5 items.
Koha's import would stop at record 3. Nothing from there on would be imported.

STOPS THE IMPORT
  A library code that is not in this Koha (952 $a)
    "MAIN" in record 3 (2 times)
    Koha:  The import stops at this record. The records before it stay in the catalogue.
    To do: Add the library in Koha (Administration, then Libraries), or correct the code in the file.
  A library code that is not in this Koha (952 $b)
    "main" in record 4
    Koha:  The import stops at this record. The records before it stay in the catalogue.
    To do: Add the library in Koha (Administration, then Libraries), or correct the code in the file.

LEFT OUT
  A record that cannot be read
    "Record length "not a" is not numeric" in record 5
    Koha:  Koha leaves the record out.
    To do: Export the record again, or repair the file: https://kohasolutions.com/koha-tools/marc-file-checker

WRONG DATA
  A value longer than Koha can hold (952 $p)
    "1002-XXXXXXXXXXXXXXXXXXXXXXXXXXXXXX" in record 2
    Koha:  Koha keeps the first 32 of 35 characters of barcode, with no message.
    To do: Shorten the value in the file.

NOT CHECKED
  Barcodes that are in Koha already: this profile has no barcodes.
```
<!-- sample:end -->

## Check a file on another computer

Save what your Koha holds in a profile, on the server, then use it anywhere:

```bash
sudo koha-shell -c "perl /opt/koha-import-check-1.0.0/bin/koha-import-check --save-profile /tmp/library.json" library
perl bin/koha-import-check --profile library.json books.mrc
```

The profile holds your library codes, item types, authorised values, item fields and their lengths. It has no patron data,
and no barcodes unless you add `--with-barcodes`. Without them, barcodes that are in Koha already cannot be checked, and
the report says so. Save it again when your codes change.

Outside a Koha server you need Perl with `MARC::Record`, `MARC::File::XML` and `Text::CSV`. On Debian and Ubuntu, or on
Windows in [WSL](https://learn.microsoft.com/windows/wsl/install) (`wsl --install` gives you an Ubuntu):

```bash
sudo apt install libmarc-record-perl libmarc-xml-perl libtext-csv-perl
```

## What it finds

| Effect in Koha | Found |
|---|---|
| **Stops the import** | a library code that is not in your Koha; a barcode that becomes the same as another one once Koha cleans or cuts it |
| **Left out** | an item whose barcode is in Koha already, or twice in the file; a record that cannot be read |
| **Wrong data** | values that are too long; dates and numbers Koha cannot read, or reads differently (31/12/20 becomes 2031-12-20); item types, locations, collections and statuses that your Koha does not have; items without a library or an item type; records without a title; damaged records; text that is not UTF-8, or MARCXML that does not say it is |
| **Good to know** | UTF-8 text in a record that does not say so |

Koha behaves differently when `strict_sql_modes` is 1 in `koha-conf.xml`: many values that are otherwise changed then stop the
import. The command reads that setting and reports what *your* Koha would do.

It repairs nothing. The free [MARC file checker](https://kohasolutions.com/koha-tools/marc-file-checker) repairs common
faults in the browser.

## Options

| Option | What it does | Default |
|---|---|---|
| `--profile FILE` | use a saved profile instead of the Koha on this server | |
| `--save-profile FILE` | write the profile of the Koha on this server | |
| `--with-barcodes` | put the barcodes of all items in that profile too | no |
| `--items add\|replace` | what you will choose in Koha for items: add them, or replace those with the same barcode | `add` |
| `--format text\|json\|csv` | a report to read, for scripts, or for a spreadsheet with every finding | `text` |
| `--version`, `--help` | | |

**Exit code:** 0 nothing to correct, 1 some data would be wrong, 2 the import would stop or leave something out, 3 the
check could not run.

## Large files

<!-- size:start -->
| 100,000 records, 150,000 items | Time | Memory |
|---|---|---|
| on the Koha server, which has 500,000 items | 2 min 33 s | 239 MB |
| with a saved profile | 2 min 14 s | 52 MB |
| with a saved profile, every item with five faults | 2 min 52 s | 160 MB |

Measured on one core of an Intel Core i5-8400H CPU @ 2.50GHz, a laptop processor, with a file of 84 MB. About 215 MB of the memory on the server is Koha itself.
<!-- size:end -->

## What it does not check

- Which records are in Koha already. With `--items replace`, Koha leaves out the items of every record that matches none
  in Koha, and does not count them.
- Cataloguing rules. [MARC::Lint](https://metacpan.org/pod/MARC::Lint) does that.
- UNIMARC, authority records, and plugins that change the file when it is staged.

## Is it right?

Every test file is given to this command and then to Koha's own import, on a throwaway database, and what the command said
is compared with what Koha saved: **<!-- agree:start -->666 of 666 agree<!-- agree:end -->**. [TESTED.md](TESTED.md) has the record.

## Use it from Perl

```perl
use Koha::Contrib::ImportCheck;
use Koha::Contrib::ImportCheck::Profile;

my $profile = Koha::Contrib::ImportCheck::Profile->load('library.json');
my $report  = Koha::Contrib::ImportCheck->new( profile => $profile )->check_file('books.mrc');
print $report->as_text;
```

## Security

It reads the settings of your Koha as the user of the Koha site and opens a read-only database session, in which the
database refuses every write. It sends nothing over the network.

## Contributing

Faults and ideas are welcome as [issues](https://github.com/kohasolutions/koha-import-check/issues), best with a small MARC
file without real patron or library data. `make -f dev.mk test` runs the tests and `make -f dev.mk lint` the style checks, both in the
Koha container image. `make -f dev.mk agree` compares the command with Koha's own import, `size` measures a large file, and
`test-live` only reads a running Koha.

## Related

- [Barcodes in Koha](https://kohasolutions.com/knowledge-base/koha-barcodes)
- [koha-backup](https://github.com/kohasolutions/koha-backup): make a backup before a large import
- [koha-health-check](https://github.com/kohasolutions/koha-health-check): find what is wrong on a Koha server

<!-- about:start -->
## About Koha Solutions

**Koha Solutions** helps libraries run Koha well: Koha hosting, migration and support for libraries worldwide.
Our mission: empowering libraries with smart digital solutions.

We work with college, university, school and public libraries, entirely online. What we do:

- **Koha Cloud** ([myopac.com](https://myopac.com)): Koha's library workflows as a fully managed service. We set it
  up, host it, back it up and upgrade it, so the library can look after its readers instead of a server.
- **Koha Certificate** ([kohasolutions.com/koha-certificate](https://kohasolutions.com/koha-certificate)): Koha
  training on a running library system, with assignments scored from the work trainees actually do.
- **Custom websites** for libraries and institutions, built by the same team
  ([kohasolutions.com/custom-website](https://kohasolutions.com/custom-website)).
- **Services** for libraries that run their own Koha: installation, migration from other systems, support,
  customisation, RFID and multilingual catalogues ([kohasolutions.com/koha-services](https://kohasolutions.com/koha-services)).

The tools in this organisation are free and open source, built from the problems we solve for libraries every day.
Practical answers to everyday Koha questions are in our [knowledge base](https://kohasolutions.com/knowledge-base).

**Talk to us:** [kohasolutions.com/contact](https://kohasolutions.com/contact) ·
[LinkedIn](https://www.linkedin.com/company/kohasolutions) · [YouTube](https://www.youtube.com/@kohasolutions) ·
[GitHub](https://github.com/kohasolutions)
<!-- about:end -->

## Licence

GPL-3.0-or-later, the licence of Koha, whose modules it loads.

---
Not affiliated with or endorsed by the Koha Community; Koha is free software at https://koha-community.org.
