# koha-import-check

Check a MARC file against your own Koha before you import it: which records would stop the import, and which values Koha
would change without a message.

**In development, not released.** On the Koha server, where `library` is the name of the Koha site:

```bash
sudo koha-shell -c "koha-import-check books.mrc" library
```

Anywhere else, with a profile saved on the server. It holds codes and field lengths, and no patron data:

```bash
koha-import-check --save-profile library.json
koha-import-check --profile library.json books.mrc
```

It finds:

- library codes and item types that your Koha does not have, or that are missing
- barcodes that are in Koha already, are twice in the file, or become the same once Koha cleans or cuts them
- values that are too long, and dates and numbers Koha cannot read
- locations, collections and statuses that are not in your authorised values
- records with no title, damaged records, and text that is not UTF-8

It never writes to Koha: its database session is read only.

**How it is tested:** `make agree` gives each test file to the tool and then to Koha's own import, on a throwaway database, and
compares what the tool said with what Koha saved. `t/agreement/last-run.txt` is the last run.

`make test` runs the tests and `make lint` the style checks, both in the Koha container image. `make test-live` runs
the read-only tests on a real Koha.

Licence: GPL-3.0-or-later, the licence of Koha. Not affiliated with or endorsed by the Koha Community; Koha is free
software at https://koha-community.org.
