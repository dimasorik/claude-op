#!/usr/bin/env bash
# Sets up the demo: a "Demo Postgres" item in 1Password and a local Postgres that uses its password.
# The password is generated here and goes straight into 1Password; it is never printed.
# Usage: demo/setup.sh [vault]   (default vault: Demo; created if missing)
# Re-run on the day you record: "today" in the data is the day the container is created.
set -euo pipefail
vault="${1:-Demo}"
item="Demo Postgres"
name=claude-op-demo
port=5433
here="$(cd "$(dirname "$0")" && pwd)"

# not `op whoami`: with desktop app integration it reports "not signed in" until a command unlocks op
op vault list >/dev/null || { echo "Unlock the 1Password app (or run op signin) and try again" >&2; exit 1; }
op vault get "$vault" >/dev/null 2>&1 || op vault create "$vault" >/dev/null

if ! op item get "$item" --vault "$vault" >/dev/null 2>&1; then
  tmp=$(mktemp); trap 'rm -f "$tmp"' EXIT
  op item template get Database | jq --arg pw "$(openssl rand -hex 16)" --arg port "$port" '
    .title = "Demo Postgres"
    | .fields |= map(
        if .id == "database_type" then .value = "postgresql"
        elif .id == "hostname" then .value = "localhost"
        elif .id == "port" then .value = $port
        elif .id == "database" then .value = "shop"
        elif .id == "username" then .value = "demo"
        elif .id == "password" then .value = $pw
        else . end)' > "$tmp"
  op item create --vault "$vault" --template "$tmp" >/dev/null
  echo "Created 1Password item \"$item\" in vault \"$vault\""
fi

docker rm -f "$name" >/dev/null 2>&1 || true
# op run puts the real password in POSTGRES_PASSWORD; docker -e passes it into the container.
POSTGRES_PASSWORD="op://$vault/$item/password" op run -- docker run -d --name "$name" \
  -e POSTGRES_PASSWORD -e POSTGRES_USER=demo -e POSTGRES_DB=shop \
  -p "$port:5432" -v "$here/seed.sql:/docker-entrypoint-initdb.d/seed.sql:ro" postgres:17 >/dev/null

for _ in $(seq 30); do
  docker exec "$name" psql -U demo -d shop -tAc 'select count(*) from orders' >/dev/null 2>&1 && break
  sleep 1
done
echo "Demo Postgres is up on localhost:$port: $(docker exec "$name" psql -U demo -d shop -tAc "select count(*) from orders where created_at >= current_date") orders today."
echo "Stop it with: docker rm -f $name"
