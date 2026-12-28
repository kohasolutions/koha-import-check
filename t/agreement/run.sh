#!/usr/bin/env bash
# What the tool says against what Koha's import does, for every file of agree.pl. The sample database is copied once (only read)
# into a throwaway MariaDB in memory; one-off containers import into it with strict_sql_modes 0 (a normal install) and 1.
#   RANDOM_FILES=200 SEED=1000 SHARDS=3 ONLY='barcode' KEEP=t/agreement/last-run.txt bash t/agreement/run.sh
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); tool=$(cd "$here/../.." && pwd)
src=${KOHA_SRC_DIR:?the folder of the Koha source}; db_box=${KOHA_DB:-koha-db-1} db_name=${KOHA_DB_NAME:-koha_kohadev} net=${KOHA_NET:-koha_kohanet}
shards=${SHARDS:-3} random=${RANDOM_FILES:-150}; work=$(mktemp -d); t0=$SECONDS
say() { echo "$((SECONDS - t0))s $*"; }
cleanup() { docker ps -aq --filter label=kic-agree | xargs -r docker rm -f >/dev/null 2>&1 || true; rm -rf "$work"; }
trap cleanup EXIT
pw=$(docker exec "$db_box" printenv MYSQL_ROOT_PASSWORD)
docker run -d --name kica-db --label kic-agree --network "$net" --memory 3g --tmpfs /var/lib/mysql:size=2200m -e MARIADB_ROOT_PASSWORD=kic mariadb:11.8 \
  --innodb-flush-log-at-trx-commit=0 --innodb-doublewrite=0 --sync-binlog=0 --innodb-log-file-size=64M >/dev/null
docker run -d --name kica-mem --label kic-agree --network "$net" --memory 300m memcached:alpine -m 256 >/dev/null
docker exec -e MYSQL_PWD="$pw" "$db_box" mariadb-dump -uroot --single-transaction "$db_name" > "$work/dump.sql"
db() { docker exec -i -e MYSQL_PWD=kic kica-db mariadb -uroot "$@"; }
for _ in $(seq 60); do docker logs kica-db 2>&1 | grep -q 'init process done' && db -h127.0.0.1 -e 'select 1' >/dev/null 2>&1 && break; sleep 1; done; say "database up"
one() {
  local strict=$1 shard=$2 s=$1_$2; local name=koha_importcheck_$s w="$work/$1_$2"; mkdir -p "$w"
  db -e "CREATE DATABASE $name CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"; db "$name" < "$work/dump.sql"
  db "$name" -e "UPDATE systempreferences SET value='polling' WHERE variable='JobsNotificationMethod'"
  sed -E "s#<strict_sql_modes>.*#<strict_sql_modes>$strict</strict_sql_modes>#; s#<database>.*#<database>$name</database>#; s#<hostname>.*#<hostname>kica-db</hostname>#; s#<user>.*#<user>root</user>#; s#<pass>.*#<pass>kic</pass>#; s#<db_scheme>.*#<db_scheme>mysql</db_scheme>#; s#<port>.*#<port>3306</port>#; s#<enable_plugins>.*#<enable_plugins>0</enable_plugins>#; s#<memcached_servers>.*#<memcached_servers>kica-mem:11211</memcached_servers>#; s#<memcached_namespace>.*#<memcached_namespace>$name</memcached_namespace>#; s#<log4perl_conf>.*#<log4perl_conf>/work/log4perl.conf</log4perl_conf>#; s#__[A-Z_]+__##g" "$src/etc/koha-conf.xml" > "$w/koha-conf.xml"
  printf 'log4perl.rootLogger=WARN, S\nlog4perl.appender.S=Log::Log4perl::Appender::Screen\nlog4perl.appender.S.stderr=1\nlog4perl.appender.S.layout=SimpleLayout\n' > "$w/log4perl.conf"
  docker run --rm --name "kica-$s" --label kic-agree --memory 1g --memory-swap 1g --cpus 2 --network "$net" -v "$src:/kohadevbox/koha:ro" -v "$w:/work:ro" -v "$tool:/tool:ro" \
    -e SEED="${SEED:-1000}" -e KOHA_CONF=/work/koha-conf.xml -e PERL5LIB=/kohadevbox/koha:/kohadevbox/koha/lib:/tool/lib --entrypoint perl koha/koha-testing:main /tool/t/agreement/agree.pl "$shard" "$shards" "$random" "${ONLY:-}" > "$w/out" 2> "$w/err" || { echo "$s failed"; tail -25 "$w/err"; return 1; }
  sed -n 's/^###JSON###//p' "$w/out" > "$work/$s.json"; say "strict $strict, part $shard done"
}
pids=(); for m in 0 1; do for ((h = 0; h < shards; h++)); do one $m "$h" & pids+=($!); done; done
r=0; for p in "${pids[@]}"; do wait "$p" || r=1; done; [ $r = 0 ] || exit 1
{ echo "koha-import-check $(git -C "$tool" describe --always --dirty), $(date -u +%FT%TZ), database $(db -N -e 'SELECT VERSION()')"; for m in 0 1; do
  jq -rs --arg m $m '"strict_sql_modes \($m): Koha \(.[0].koha), \(map(.files)|add) files, \(map(.agree)|add) agree",
    ([.[].seen|to_entries[]]|group_by(.key)|map("  \(map(.value)|add) x \(.[0].key)")|.[]),
    (map(.differ)|add|.[]|"DIFFERS \(.case)\n   tool: \(.says)\n   Koha: \(.did) \(.status) \(.died // "") \(.log)\n   file: \(.records)"), "seconds: \(map(.time))"' "$work/${m}"_*.json
done; } | tee "$work/result"
[ -z "${KEEP:-}" ] || cp "$work/result" "$KEEP"
! grep -q '^DIFFERS' "$work/result"
