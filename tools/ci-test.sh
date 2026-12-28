#!/usr/bin/env bash
# On a clean Debian or Ubuntu: installs the packages a Koha server has, runs the tests, builds the CPAN file, and tests and installs that.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq --no-install-recommends perl make libmarc-record-perl libmarc-xml-perl libtext-csv-perl libtest-pod-perl >/dev/null
perl -e 'print "Perl $^V\n"'
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
cp -r . "$work/src"; cd "$work/src"
prove -j4 -l t/
perl Makefile.PL >/dev/null
make manifest >/dev/null 2>&1
make dist >/dev/null
mkdir "$work/dist"; tar xzf Koha-Contrib-ImportCheck-*.tar.gz -C "$work/dist" --strip-components=1; cd "$work/dist"
perl Makefile.PL; make >/dev/null; make test; make install >/dev/null
cd /; koha-import-check --version
code=0; koha-import-check --profile "$work/dist/examples/library.json" "$work/dist/examples/books.mrc" >/dev/null || code=$?
[ "$code" = 2 ] || { echo "the installed command ended with $code, not 2"; exit 1; }
