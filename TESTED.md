# Tested

<!-- Written by `node tools/readme.mjs` from t/agreement/last-run.txt and t/size/last-run.txt. Do not edit by hand. -->

## Against Koha's own import

Each file was checked with this command and then staged and imported by Koha's own code, on a throwaway copy of a database. What the
command said was compared with the rows Koha saved. Some files have one known fault each, the rest are made at random.

| | |
|---|---|
| Koha | **26.11.00.000** |
| Database | 11.8.10-MariaDB-ubu2404 |
| Run at | 2026-12-28T06:41:39Z |
| Code | d7452f4 |
| `strict_sql_modes` 0 (a normal installation) | 333 of 333 files agree |
| `strict_sql_modes` 1 | 333 of 333 files agree |
| Result | **666 of 666 agree** |

The full log is [t/agreement/last-run.txt](t/agreement/last-run.txt).

## Large files

| 100,000 records, 150,000 items | Time | Memory |
|---|---|---|
| on the Koha server, which has 500,000 items | 2 min 33 s | 239 MB |
| with a saved profile | 2 min 14 s | 52 MB |
| with a saved profile, every item with five faults | 2 min 52 s | 160 MB |

Run at 2026-12-28T06:38:05Z with code 95c96db, on one core of an Intel Core i5-8400H CPU @ 2.50GHz. Log: [t/size/last-run.txt](t/size/last-run.txt).

## Systems

The unit tests run on Debian 12 and 13 and Ubuntu 22.04 and 24.04, with the Perl and the packages of each, on
[every change](https://github.com/kohasolutions/koha-import-check/actions). Imports were compared on Koha 26.11.00.000 only: another release of Koha may behave
differently.
