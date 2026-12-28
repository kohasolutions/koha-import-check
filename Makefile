# make test    unit tests in the Koha container image, with no network and no Koha database
# make test-live  the read-only tests on the Koha of the container koha-koha-1
# make agree  what the tool says against what Koha's import does, on a throwaway database (KOHA_SRC_DIR=the Koha source)
# make lint    perltidy and perlcritic, in the same image
# make sample  write examples/books.mrc again
.PHONY: test agree test-live lint sample
IMAGE ?= koha/koha-testing:main
IN = docker run --rm --pull never --network none --memory 1g --user "$$(id -u):$$(id -g)" -e HOME=/tmp -w /src --entrypoint
FILES = bin/koha-import-check $$(find lib t examples -name '*.p[lm]' -o -name '*.t')
agree:
	KEEP=t/agreement/last-run.txt bash t/agreement/run.sh
test-live:
	bash t/live/run.sh
test:
	$(IN) prove -v "$(CURDIR):/src:ro" $(IMAGE) -j4 -Ilib -It/lib t/
lint:
	$(IN) bash -v "$(CURDIR):/src:ro" $(IMAGE) -c 'for f in $(FILES); do perltidy -st $$f | diff -q - $$f >/dev/null || { echo "not tidy: $$f"; bad=1; }; done; perlcritic --quiet bin lib examples || bad=1; perlcritic --quiet --severity 5 t || bad=1; exit $${bad:-0}'
sample:
	$(IN) perl -v "$(CURDIR):/src" $(IMAGE) -Ilib -It/lib examples/make-sample.pl
