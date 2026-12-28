# make -f dev.mk test    unit tests in the Koha container image, with no network and no Koha database
# make -f dev.mk test-live  the read-only tests on the Koha of the container koha-koha-1
# make -f dev.mk agree  what the tool says against what Koha's import does, on a throwaway database (KOHA_SRC_DIR=the Koha source)
# make -f dev.mk lint    perltidy and perlcritic, in the same image
# make -f dev.mk sample  write examples/books.mrc again
.PHONY: test agree size test-live test-systems lint lint-here sample readme
IMAGE ?= koha/koha-testing:main
IN = docker run --rm --pull never --network none --memory 1g --user "$$(id -u):$$(id -g)" -e HOME=/tmp -w /src --entrypoint
FILES = bin/koha-import-check Makefile.PL $$(find lib t examples -name '*.p[lm]' -o -name '*.t')
agree:
	KEEP=t/agreement/last-run.txt bash t/agreement/run.sh
test-live:
	bash t/live/run.sh
test:
	$(IN) prove -v "$(CURDIR):/src:ro" $(IMAGE) -j4 -Ilib -It/lib t/
# The same on this computer, for GitHub.
lint-here:
	@for f in $(FILES); do perltidy -st $$f | diff -q - $$f >/dev/null || { echo "not tidy: $$f"; bad=1; }; done; perlcritic --quiet bin lib examples || bad=1; perlcritic --quiet --severity 5 t || bad=1; exit $${bad:-0}
lint:
	$(IN) make -v "$(CURDIR):/src:ro" $(IMAGE) -s -f dev.mk lint-here
# The tests on each system Koha runs on, with that system's own Perl and packages. It downloads them.
test-systems:
	@for s in debian:12 debian:13 ubuntu:22.04 ubuntu:24.04; do ( docker run --rm --memory 1g -v "$(CURDIR):/src:ro" $$s bash /src/tools/ci-test.sh > /tmp/kic-$$(echo $$s | tr : -).log 2>&1 && echo "$$s passed: $$(grep -m1 'Perl v' /tmp/kic-$$(echo $$s | tr : -).log)" || { echo "$$s FAILED"; tail -20 /tmp/kic-$$(echo $$s | tr : -).log; } ) & done; wait
size:
	KEEP=t/size/last-run.txt bash t/size/run.sh
# TESTED.md and the sample and sizes in README.md, from the last runs
readme:
	node tools/readme.mjs && node tools/sync-about.mjs
sample:
	$(IN) perl -v "$(CURDIR):/src" $(IMAGE) -Ilib -It/lib examples/make-sample.pl
