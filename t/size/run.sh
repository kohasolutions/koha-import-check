#!/usr/bin/env bash
# Time and memory for a large file: 100,000 records checked against a Koha with 500,000 items more than its sample data, in a throwaway
# database in memory (the shared one is only read), and with a saved profile. One file is clean but for 1,000 barcodes that
# Koha has already; in the other every item has five faults, the worst case for memory.
#   KOHA_SRC_DIR=the Koha source  [RECORDS=100000 ITEMS=500000 KEEP=t/size/last-run.txt]  bash t/size/run.sh
set -euo pipefail
tool=$(cd "$(dirname "$0")/../.." && pwd); src=${KOHA_SRC_DIR:?the folder of the Koha source}
db_box=${KOHA_DB:-koha-db-1} db_name=${KOHA_DB_NAME:-koha_kohadev} net=${KOHA_NET:-koha_kohanet} image=koha/koha-testing:main
records=${RECORDS:-100000} items=${ITEMS:-500000}; work=$(mktemp -d); t0=$SECONDS
say() { echo "$((SECONDS - t0))s $*" >&2; }
cleanup() { docker ps -aq --filter label=kic-size | xargs -r docker rm -f >/dev/null 2>&1 || true; rm -rf "$work"; }
trap cleanup EXIT
run() { docker run --rm --pull never --label kic-size --user "$(id -u):$(id -g)" -e HOME=/tmp -v "$tool:/tool:ro" -v "$work:/w" "$@"; }

files() {
  local kind part each=$((records / 3)) pids=()
  for kind in clean bad; do for part in 0 1 2; do
    run --network none --entrypoint perl "$image" -I/tool/t/lib /tool/t/size/make-file.pl $((part * each + 1)) $((part == 2 ? records : (part + 1) * each)) "/w/$kind.$part" $([ $kind = clean ] || echo bad) & pids+=($!)
  done; done
  for part in "${pids[@]}"; do wait "$part"; done
  for kind in clean bad; do cat "$work/$kind".[012] > "$work/$kind.mrc"; rm "$work/$kind".[012]; done
  say "files made"
}
database() {
  local pw; pw=$(docker exec "$db_box" printenv MYSQL_ROOT_PASSWORD)
  docker run -d --name kics-db --label kic-size --network "$net" --memory 3g --tmpfs /var/lib/mysql:size=2200m -e MARIADB_ROOT_PASSWORD=kic mariadb:11.8 --innodb-flush-log-at-trx-commit=0 --innodb-doublewrite=0 --sync-binlog=0 >/dev/null
  docker run -d --name kics-mem --label kic-size --network "$net" --memory 100m memcached:alpine >/dev/null
  docker exec -e MYSQL_PWD="$pw" "$db_box" mariadb-dump -uroot --single-transaction "$db_name" > "$work/dump.sql"
  db() { docker exec -i -e MYSQL_PWD=kic kics-db mariadb -uroot "$@"; }
  for _ in $(seq 60); do docker logs kics-db 2>&1 | grep -q 'init process done' && db -h127.0.0.1 -e 'select 1' >/dev/null 2>&1 && break; sleep 1; done
  db -e "CREATE DATABASE koha_importcheck_size CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"; db koha_importcheck_size < "$work/dump.sql"
  # The first 1,000 have the barcodes of the first items of records 1 to 1,000 of the file.
  db koha_importcheck_size -e "INSERT INTO items (biblionumber, biblioitemnumber, barcode, homebranch, holdingbranch, itype)
    SELECT b.biblionumber, b.biblioitemnumber, IF(s.seq <= 1000, CONCAT('9', LPAD(s.seq, 8, '0'), '1'), CONCAT('S', s.seq)), 'CPL', 'CPL', 'BK'
    FROM seq_1_to_$items s JOIN (SELECT biblionumber, biblioitemnumber FROM biblioitems LIMIT 1) b; ANALYZE TABLE items" >/dev/null
  sed -E "s#<database>.*#<database>koha_importcheck_size</database>#; s#<hostname>.*#<hostname>kics-db</hostname>#; s#<user>.*#<user>root</user>#; s#<pass>.*#<pass>kic</pass>#; s#<db_scheme>.*#<db_scheme>mysql</db_scheme>#; s#<port>.*#<port>3306</port>#; s#<strict_sql_modes>.*#<strict_sql_modes>0</strict_sql_modes>#; s#<enable_plugins>.*#<enable_plugins>0</enable_plugins>#; s#<memcached_servers>.*#<memcached_servers>kics-mem:11211</memcached_servers>#; s#<memcached_namespace>.*#<memcached_namespace>size</memcached_namespace>#; s#<log4perl_conf>.*#<log4perl_conf>/w/log4perl.conf</log4perl_conf>#; s#__[A-Z_]+__##g" "$src/etc/koha-conf.xml" > "$work/koha-conf.xml"
  printf 'log4perl.rootLogger=WARN, S\nlog4perl.appender.S=Log::Log4perl::Appender::Screen\nlog4perl.appender.S.stderr=1\nlog4perl.appender.S.layout=SimpleLayout\n' > "$work/log4perl.conf"
  say "database ready: $(db koha_importcheck_size -N -e 'SELECT COUNT(*) FROM items') items"
}
files & made=$!; database; wait $made

# The peak memory is the kernel's own figure for the process (VmHWM), read by the process itself as it ends.
cat > "$work/Peak.pm" <<'P'
package Peak; use Time::HiRes; my $t = Time::HiRes::time();
END { my $code = $?; open my $s, '<', '/proc/self/status'; my ($kb) = map { /VmHWM:\s+(\d+)/ } <$s>; printf {*STDERR} "PEAK %.0f s, %.0f MB, exit %d\n", Time::HiRes::time() - $t, $kb / 1024, $code; $? = $code } 1;
P
check() { # name, file, options
  local name=$1 file=$2; shift 2
  run --memory 2g --cpus 1 --network "$net" -v "$src:/kohadevbox/koha:ro" -e KOHA_CONF=/w/koha-conf.xml -e PERL5LIB=/w:/tool/lib:/kohadevbox/koha:/kohadevbox/koha/lib --entrypoint perl "$image" \
    -MPeak /tool/bin/koha-import-check "$@" ${file:+"/w/$file.mrc"} > "$work/$name.out" 2> "$work/$name.err" || true
  say "$name: $(grep PEAK "$work/$name.err" || tail -3 "$work/$name.err")"
}
check profile "" --save-profile /w/library.json
check koha-clean clean & check offline-clean clean --profile /w/library.json & check offline-bad bad --profile /w/library.json & check offline-bad-csv bad --profile /w/library.json --format csv &
wait
{
  echo "koha-import-check $(git -C "$tool" describe --always --dirty), $(date -u +%FT%TZ)"
  echo "Koha $(sed -n 's/^.*VERSION = "\(.*\)".*/\1/p' "$src/Koha.pm"), $(db -N -e 'SELECT VERSION()'), $(sed -n 's/^model name.*: //p' /proc/cpuinfo | head -1), one processor core for each run"
  echo "$records records in each file; clean.mrc $(($(stat -c %s "$work/clean.mrc") / 1000000)) MB, bad.mrc $(($(stat -c %s "$work/bad.mrc") / 1000000)) MB"
  for n in koha-clean:'checked on the Koha server, 1,000 barcodes in Koha already' offline-clean:'the same file with a saved profile' offline-bad:'every item with five faults, text report' offline-bad-csv:'the same, CSV report'; do
    echo "${n#*:}: $(sed -n 's/^PEAK //p' "$work/${n%%:*}.err")"
  done
} | tee "$work/result"
grep -c . "$work/offline-bad-csv.out" | sed 's/^/CSV lines: /' | tee -a "$work/result"
head -6 "$work/koha-clean.out"
fail() { echo "FAILED: $*"; exit 1; }
items_in_file=$((records + (records + 1) / 2))
grep -q "$records records, $items_in_file items" "$work/koha-clean.out" || fail "records or items not counted"
[ "$(sed -n 's/^PEAK.*exit //p' "$work/koha-clean.err")" = 2 ] || fail "known barcodes not found"
grep -q ' 980 more values' "$work/koha-clean.out" || fail "not exactly 1,000 known barcodes"
grep -q 'No problems found' "$work/offline-clean.out" || fail "the clean file has problems offline"
[ -z "${KEEP:-}" ] || cp "$work/result" "$KEEP"
