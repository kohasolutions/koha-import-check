# koha-import-check

Check a MARC file against your own Koha before you import it: which records would stop the import, and which values Koha
would change without a message.

**In development, not released.** It finds library codes that Koha does not have, item values that are too long, and
records that cannot be read. It reads what your Koha holds from a profile file (`examples/library.json`).

```bash
bin/koha-import-check --profile examples/library.json examples/books.mrc
```

`make test` runs the tests and `make lint` the style checks, both in the Koha container image.

Licence: GPL-3.0-or-later, the licence of Koha. Not affiliated with or endorsed by the Koha Community; Koha is free
software at https://koha-community.org.
