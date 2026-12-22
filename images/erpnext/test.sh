#!/usr/bin/env bash
# End-to-end test of an ERPNext image, with the scripts of the real site Jobs:
# create a site with the official image, upgrade it to the new image, migrate,
# back it up, lose its files and restore it.
#
# Usage: images/erpnext/test.sh <image>
# Needs: docker, python3 with PyYAML
set -euo pipefail

IMAGE="$1"
cd "$(dirname "$0")/../.."
BASE_IMAGE=$(awk '$1 == "FROM" { print $2; exit }' images/erpnext/Dockerfile)
NAME="erpnext-test-$$"
SITE=erp-test.localhost
DB_PASSWORD="test-$RANDOM$RANDOM"   # throwaway, only for this run

cleanup() {
  docker rm -fv "$NAME-db" "$NAME-redis" >/dev/null 2>&1 || true
  docker volume rm "$NAME" "$NAME-backups" >/dev/null 2>&1 || true
  docker network rm "$NAME" >/dev/null 2>&1 || true
}
trap cleanup EXIT

step() { printf '\n==> %s\n' "$*"; }
fail() {
  echo "ERROR: $*" >&2
  exit 1
}
bench_run() {   # <image> <bash script>
  docker run --rm --network "$NAME" -v "$NAME:/home/frappe/frappe-bench/sites" \
    -v "$NAME-backups:/backups" \
    -e SITE_NAME="$SITE" -e DB_HOST="$NAME-db" -e DB_PORT=3306 \
    -e DB_ROOT_PASSWORD="$DB_PASSWORD" -e ADMIN_PASSWORD="$DB_PASSWORD" \
    "$1" bash -c "$2"
}
job_script() {   # <file>: the script that runs in the cluster
  python3 -c 'import sys, yaml
docs = {d["kind"]: d for d in yaml.safe_load_all(open(sys.argv[1]))}
job = docs.get("Job") or docs["CronJob"]["spec"]["jobTemplate"]
print(job["spec"]["template"]["spec"]["containers"][0]["args"][0])' "$1"
}

create_site=$(job_script site/base/create-site-job.yaml)
migrate=$(job_script site/base/migrate-job.yaml)
backup=$(job_script site/base/backup.yaml)

step "Start MariaDB and Valkey"
docker network create "$NAME" >/dev/null
# Writable by everyone, like a local-path volume.
docker run --rm --user 0 --entrypoint chmod -v "$NAME-backups:/backups" "$BASE_IMAGE" 777 /backups
docker run -d --name "$NAME-db" --network "$NAME" -e MARIADB_ROOT_PASSWORD="$DB_PASSWORD" \
  mariadb:11.8 --character-set-server=utf8mb4 --collation-server=utf8mb4_unicode_ci \
  --innodb-snapshot-isolation=OFF >/dev/null
docker run -d --name "$NAME-redis" --network "$NAME" valkey/valkey:8-alpine >/dev/null

step "Create a site with the official image"
bench_run "$BASE_IMAGE" "
  ls -1 apps > sites/apps.txt
  jq -n --arg db '$NAME-db' --arg redis 'redis://$NAME-redis:6379' '{db_host: \$db, db_port: 3306,
    redis_cache: \$redis, redis_queue: \$redis, redis_socketio: \$redis,
    webserver_host: \"localhost\", webserver_port: 8000}' > sites/common_site_config.json"
bench_run "$BASE_IMAGE" "$create_site"

step "Upgrade the site to $IMAGE"
bench_run "$IMAGE" "$create_site"
bench_run "$IMAGE" "$migrate"

step "Check the result"
second_run=$(bench_run "$IMAGE" "$migrate")
grep -q "already migrated" <<<"$second_run" || fail "the second run migrated again"
bench_run "$IMAGE" "bench --site $SITE list-apps" | grep erpnext_tunisia || fail "app not installed"
scheduler=$(bench_run "$IMAGE" "bench --site $SITE execute frappe.utils.scheduler.is_scheduler_disabled")
grep -qi true <<<"$scheduler" && fail "scheduler disabled"
bench_run "$IMAGE" "cd sites && ../env/bin/python - <<'PY'
import frappe

frappe.init('$SITE')
frappe.connect()
doc = frappe.new_doc('Supplier')
doc.update({'supplier_name': 'Test', 'country': 'Tunisia', 'tax_id': '1234567aam000'})
doc.run_method('validate')
assert doc.tax_id == '1234567A/A/M/000', doc.tax_id
print('Tax ID hook OK')
PY"

step "Lose the site files and restore the daily backup"
# shellcheck disable=SC2016  # expanded in the container
query='query() { MYSQL_PWD=$DB_ROOT_PASSWORD mariadb -h "$DB_HOST" -u root -Nse "$1"; }
  db=$(jq -r .db_name "sites/$SITE_NAME/site_config.json")'
# shellcheck disable=SC2016
bench_run "$IMAGE" "$query"'
  query "INSERT INTO $db.tabCompany (name) VALUES (\"Backup test\")"
  echo content > "sites/$SITE_NAME/private/files/test.txt"'
bench_run "$IMAGE" "$backup"
# shellcheck disable=SC2016
bench_run "$IMAGE" 'rm -rf "sites/$SITE_NAME"'
refuses_empty_site() {   # <expected message>
  local output
  if output=$(bench_run "$IMAGE" "$create_site" 2>&1); then fail "an empty site replaced the lost one"; fi
  echo "$output"
  grep -q "$1" <<<"$output" || fail "wrong error for a lost site"
}
refuses_empty_site "holds 1 company"
# shellcheck disable=SC2016
bench_run "$IMAGE" 'export MYSQL_PWD=$DB_ROOT_PASSWORD
  for db in $(mariadb -h "$DB_HOST" -u root -Nse "SHOW DATABASES LIKE \"\\_%\""); do
    mariadb -h "$DB_HOST" -u root -e "DROP DATABASE $db; DROP USER $db"
  done'
refuses_empty_site "the backups above exist"
# The commands of docs/backups.md.
# shellcheck disable=SC2016
bench_run "$IMAGE" 'set -e
  BACKUP=$(ls -d /backups/daily/*/ | tail -n 1)
  mkdir -p "sites/$SITE_NAME"
  cp "$BACKUP"/*-site_config_backup.json "sites/$SITE_NAME/site_config.json"
  bench --site "$SITE_NAME" restore --force \
    --db-root-username root --db-root-password "$DB_ROOT_PASSWORD" \
    --with-public-files "$BACKUP"/*localhost-files.tar \
    --with-private-files "$BACKUP"/*-private-files.tar \
    "$BACKUP"/*-database.sql.gz
  DB=$(jq -r .db_name "sites/$SITE_NAME/site_config.json")
  DB_PASS=$(jq -r .db_password "sites/$SITE_NAME/site_config.json")
  MYSQL_PWD=$DB_ROOT_PASSWORD mariadb -h "$DB_HOST" -u root -e "
    CREATE USER IF NOT EXISTS \"$DB\"@\"%\" IDENTIFIED BY \"$DB_PASS\";
    GRANT ALL PRIVILEGES ON \`$DB\`.* TO \"$DB\"@\"%\";"'
# shellcheck disable=SC2016
bench_run "$IMAGE" "$query"'
  [ "$(query "SELECT COUNT(*) FROM $db.tabCompany WHERE name=\"Backup test\"")" = 1 ] || exit 1
  [ "$(cat "sites/$SITE_NAME/private/files/test.txt")" = content ]' || fail "data missing after the restore"
bench_run "$IMAGE" "$create_site" | grep "is OK, nothing to do" || fail "the restored site is not usable"

step "Check that a broken site with company data is not recreated"
# shellcheck disable=SC2016  # expanded in the container
bench_run "$IMAGE" '
  db=$(jq -r .db_name "sites/$SITE_NAME/site_config.json")
  export MYSQL_PWD=$DB_ROOT_PASSWORD
  mariadb -h "$DB_HOST" -u root "$db" -e "INSERT INTO tabCompany (name) VALUES (\"Test\"); DROP TABLE tabSingles"'
broken_run=$(bench_run "$IMAGE" "$create_site" 2>&1) || true
echo "$broken_run"
grep -q "keeping it" <<<"$broken_run" || fail "the site was not protected"

printf '\nImage test passed.\n'
