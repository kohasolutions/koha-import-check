#!/usr/bin/env bash
# Copies the tool into a Koha container and runs the live tests there as the user of the Koha site.
set -euo pipefail
box=${KOHA_CONTAINER:-koha-koha-1} site=${KOHA_SITE:-kohadev} src=${KOHA_SRC:-/kohadevbox/koha}
cd "$(dirname "$0")/../.."
work=$(docker exec "$box" mktemp -d)
trap 'docker exec "$box" rm -rf "$work"' EXIT
tar c bin lib t examples | docker exec -i "$box" tar x --no-same-owner -C "$work"
docker exec "$box" chmod -R a+rX "$work"
koha() { docker exec "$box" koha-shell "$site" -c "cd $work && PERL5LIB=$src:$src/lib:lib $1"; }
koha "perl t/live/koha.t"
code=0; koha "perl bin/koha-import-check examples/books.mrc" || code=$?
[ "$code" = 2 ] || { echo "the command ended with $code, not 2"; exit 1; }
