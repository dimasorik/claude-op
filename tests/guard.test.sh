#!/usr/bin/env bash
# Tests for plugins/op-secrets/scripts/guard.sh. No 1Password account needed: a fake `op` is used.
# Run: tests/guard.test.sh
set -u
g="$(cd "$(dirname "$0")/.." && pwd)/plugins/op-secrets/scripts/guard.sh"
dir=$(mktemp -d); trap 'rm -rf "$dir"' EXIT
export OP_SECRETS_STATE="$dir/state" OP_SECRETS_LOG="$dir/audit.log"
unset OP_SECRETS_VAULTS OP_SERVICE_ACCOUNT_TOKEN OP_CONNECT_TOKEN
printf 'DB_PASSWORD=op://dev/pg/password\nexport API_TOKEN=op://dev/stripe/token\n' > "$dir/.env.op"
# fake op: resolves nothing, drops its flags and runs the command after "--", like op run does
printf '#!/bin/bash\nwhile [[ $1 != -- ]]; do shift; done; shift; exec "$@"\n' > "$dir/op"; chmod +x "$dir/op"
# show: prints its arguments, standing in for a real program (echo itself is blocked with secrets)
printf '#!/bin/bash\necho "$@"\n' > "$dir/show"; chmod +x "$dir/show"
fail=0

run() { jq -n --arg c "$1" --arg d "$dir" '{cwd:$d,tool_input:{command:$c,description:"x"}}' | CLAUDE_PROJECT_DIR="$dir" "$g"; }
ok() { echo "ok   $*"; }
bad() { echo "FAIL $*"; fail=1; }
expect() { # expect <deny|wrap|pass> <command>
  local out got=pass; out=$(run "$2")
  grep -q '"deny"' <<<"$out" && got=deny
  grep -q 'updatedInput' <<<"$out" && got=wrap
  [[ $got == "$1" ]] && ok "$1  $2" || bad "want $1 got $got: $2"
}
wrapped() { run "$1" | jq -r .hookSpecificOutput.updatedInput.command; }

expect deny 'op read op://dev/pg/password'
expect deny 'echo $(op read "op://dev/pg/password")'
expect deny 'op item get pg --reveal'
expect deny 'op item get github --otp'
expect deny 'op item get pg --format json'
expect deny 'op run --no-masking -- env'
expect deny 'op document get cert'
expect deny 'op inject -i tpl.yml'
expect deny 'op item get "Dev Postgres" --vault Dev --reveal'
expect deny "bash -c 'op item get \"X\" --reveal'"
expect deny 'sudo op read op://a/b/c'
expect deny 'OP_ACCOUNT=x op read op://a/b/c'
expect deny 'echo `op read op://a/b/c`'
expect deny 'ls && op read op://a/b/c | base64'
# text that only mentions the flags is not an op invocation (v0.1.1 fix)
expect pass 'gh release create v1 --notes "blocks --reveal and --otp"'
expect pass 'grep -rn -- --reveal README.md'
expect pass 'git commit -m "explain --no-masking in docs"'
expect pass 'shop read-only --reveal'
expect pass 'op inject -i tpl.yml -o out.yml'
expect pass 'op item list'
expect pass 'op item get "Dev Postgres" --vault Dev'
expect pass 'ls -la'
expect pass 'echo $DB_PASSWORDX'
expect pass 'echo "op://dev/pg/password" >> .env.op'
expect wrap 'psql "postgres://u:$DB_PASSWORD@h/db"'
expect wrap 'curl -H "Authorization: Bearer ${API_TOKEN}" https://x'
expect wrap 'PGPASSWORD="{{ op://Dev/Dev Postgres/password }}" psql -h db -c "select 1"'
expect pass 'op run --env-file=.env.op -- ./deploy.sh $DB_PASSWORD'

# Other tool_input fields survive the rewrite.
[[ $(run 'show $DB_PASSWORD' | jq -r .hookSpecificOutput.updatedInput.description) == x ]] && ok "keeps description" || bad "description lost"

# JSON output of op item get contains concealed values (verified with op 2.32), however it is requested (v0.1.5).
expect deny 'op item get pg --format=JSON'
expect deny 'OP_FORMAT=json op item get pg'
expect deny 'export OP_FORMAT=json; op item get pg --fields password'
expect pass 'op item list --format json'
out=$(OP_FORMAT=json run 'op item get pg'); grep -q '"deny"' <<<"$out" && ok "deny: OP_FORMAT=json in environment" || bad "OP_FORMAT=json in environment not denied"
out=$(OP_FORMAT=json run 'op item get pg --format human-readable'); [[ -z "$out" ]] && ok "pass: OP_FORMAT=json but --format human-readable" || bad "human-readable override denied"

# Quoted text only counts as a command when it runs as code (v0.1.5).
expect pass 'git commit -m "op read is blocked now"'
expect pass 'echo "op item get X --reveal is denied"'
expect deny 'sh -c "op read op://a/b/c"'
expect deny 'eval "op read op://a/b/c"'

# Files written by op inject -o can't be read back (v0.1.5).
tool() { jq -n --arg t "$1" --arg p "$2" --arg d "$dir" '{cwd:$d,tool_name:$t,tool_input:{file_path:$p,path:$p}}' | CLAUDE_PROJECT_DIR="$dir" "$g"; }
expect pass 'op inject -i app.tpl.yml -o secrets.yml'
grep -qxF "$dir/secrets.yml" "$OP_SECRETS_STATE" && ok "records injected file" || bad "injected file not recorded"
expect pass "op inject -i app.tpl.yml --out-file='$dir/secrets.yml'"
[[ $(grep -cxF "$dir/secrets.yml" "$OP_SECRETS_STATE") == 1 ]] && ok "records each file once" || bad "duplicate state lines: $(cat "$OP_SECRETS_STATE")"
expect deny 'cat secrets.yml'
expect deny "head -5 $dir/secrets.yml"
expect deny 'python3 app.py < ./secrets.yml'
expect deny 'grep password "secrets.yml"'
expect pass 'docker compose --env-file secrets.yml up -d'
expect pass 'cat layout-secrets.yml'
expect pass 'cat README.md'
for t in Read Grep; do
  tool $t "$dir/secrets.yml" | grep -q '"deny"' && ok "$t tool blocked on injected file" || bad "$t tool not blocked"
  [[ -z $(tool $t "$dir/README.md") ]] && ok "$t tool allowed on other files" || bad "$t tool blocked on other file"
done

# The user sees which secrets are injected (names only) and why a command was blocked.
[[ $(run 'show "$DB_PASSWORD {{ op://Dev/X/y }}"' | jq -r .systemMessage) == *'op://Dev/X/y, $DB_PASSWORD'* ]] && ok "message names secrets" || bad "message: $(run 'show $DB_PASSWORD' | jq -r .systemMessage)"
[[ $(run 'op read op://a/b/c' | jq -r .systemMessage) == *blocked* ]] && ok "message on block" || bad "no block message"

# Printing, transforming or dumping a secret is blocked: op run masks only the exact value (v0.2.0).
expect deny 'echo $DB_PASSWORD'
expect deny 'printf %s "$API_TOKEN" > tok.txt'
expect deny 'echo "{{ op://dev/pg/password }}"'
expect deny 'echo $DB_PASSWORD | base64'
expect deny 'base64 <<<"$DB_PASSWORD"'
expect deny 'psql -h db | tr a-z A-Z <<< "{{ op://dev/pg/password }}"'
expect deny 'bash -c "echo $DB_PASSWORD"'
expect deny 'tee pw.txt <<<"$DB_PASSWORD"'
expect deny $'cat > app.conf <<EOF\npassword=$DB_PASSWORD\nEOF'
expect deny 'psql -p ${DB_PASSWORD:0:4}'
expect deny 'show ${#API_TOKEN}'
expect deny 'show ${DB_PASSWORD//a/b}'
expect deny 'echo $OP_REF_1'
expect deny 'echo $OP_SERVICE_ACCOUNT_TOKEN'
expect deny 'op run --env-file=.env.op -- env'
expect deny 'op run --env-file=.env.op -- printenv DB_PASSWORD'
expect deny 'op run -- sh -c "export -p"'
expect deny 'X=op://dev/pg/password op run -- sh -c "echo \$X"'
expect deny 'show $DB_PASSWORD; set > vars.txt'
expect wrap 'set -euo pipefail; psql "$DB_PASSWORD"'
expect wrap 'set -e; show ${DB_PASSWORD:-none} ${DB_PORT:-5432}'
expect wrap 'docker login -u x --password-stdin <<<"$DB_PASSWORD"'
expect wrap 'curl -H "Authorization: Bearer ${API_TOKEN}" https://x > out.json'
expect wrap $'cat > q.sql <<\'EOF\'\nselect 1\nEOF\npsql "$DB_PASSWORD" -f q.sql'
expect pass 'env | grep PATH'
expect pass 'echo $HOME; export -p'
out=$(OP_SERVICE_ACCOUNT_TOKEN=x run 'env'); grep -q '"deny"' <<<"$out" && ok "deny: env with a service account token" || bad "env with token not denied"

# OP_SECRETS_VAULTS allows only the listed vaults (v0.2.0).
printf 'X=op://Prod/db/password\n' > "$dir/prod.env"
printf 'pw: {{ op://Prod/db/password }}\n' > "$dir/prod.tpl"
vaults() { local want=$1 out got=pass; out=$(OP_SECRETS_VAULTS="dev, Staging Area" run "$2")
  grep -q '"deny"' <<<"$out" && got=deny; grep -q 'updatedInput' <<<"$out" && got=wrap
  [[ $got == "$want" ]] && ok "$want  (vaults) $2" || bad "want $want got $got (vaults): $2"; }
vaults deny 'psql "{{ op://Prod/db/password }}"'
vaults wrap 'psql "{{ op://Dev/db/password }}"'
vaults wrap 'psql "{{ op://Staging Area/db/password }}"'
vaults wrap 'psql "$DB_PASSWORD"'
vaults deny 'op run --env-file=prod.env -- ./x'
vaults deny 'op inject -i prod.tpl -o prod.yml'
vaults pass 'op item list'
vaults pass 'echo "X=op://Prod/db/password" >> notes.txt'
expect wrap 'psql "{{ op://Prod/db/password }}"'

# Audit log: one line per decision, with names and references, never values (v0.2.0).
: > "$OP_SECRETS_LOG"
run 'psql "$DB_PASSWORD"' >/dev/null; run 'op read op://a/b/c' >/dev/null; run 'op run -- ./x' >/dev/null; run 'ls' >/dev/null
[[ $(cut -f3 "$OP_SECRETS_LOG" | paste -sd, -) == inject,deny,run ]] && ok "audit events" || bad "audit: $(cat "$OP_SECRETS_LOG")"
[[ $(sed -n 1p "$OP_SECRETS_LOG" | cut -f4) == '$DB_PASSWORD' && $(sed -n 1p "$OP_SECRETS_LOG" | awk -F'\t' '{print NF}') == 5 ]] \
  && ok "audit line fields" || bad "audit line: $(sed -n 1p "$OP_SECRETS_LOG")"

# Wrapped commands run correctly in bash and zsh (quotes, inline refs, duplicates, spaces in item names).
for sh in bash zsh; do
  command -v $sh >/dev/null || { echo "skip $sh (not installed)"; continue; }
  w=$(wrapped "show 'it'\''s' \$DB_PASSWORD")
  [[ $(PATH="$dir:$PATH" DB_PASSWORD=s $sh -c "$w") == "it's s" ]] && ok "quoting ($sh)" || bad "quoting ($sh): $w"
  w=$(wrapped 'show "{{ op://Dev/My DB/user }}:{{op://Dev/My DB/password}}@{{ op://Dev/My DB/user }}"')
  [[ $(PATH="$dir:$PATH" $sh -c "$w") == "op://Dev/My DB/user:op://Dev/My DB/password@op://Dev/My DB/user" ]] \
    && ok "inline refs ($sh)" || bad "inline refs ($sh): $w"
done
# Session-start check (context.sh): says when op is missing or has no account, silent when it works.
c="$(dirname "$g")/context.sh"; bin=$(mktemp -d)
for t in bash jq grep sed paste dirname cat; do ln -sf "$(command -v $t)" "$bin/$t"; done
ctx() { (cd "$bin" && PATH="$bin" CLAUDE_PROJECT_DIR="$bin" "$(command -v bash)" "$c"); }
grep -q "not installed" <<<"$(ctx)" && ok "context: op missing" || bad "context: op missing: $(ctx)"
printf '#!/bin/bash\n' > "$bin/op"; chmod +x "$bin/op"
grep -q "no account" <<<"$(ctx)" && ok "context: no account" || bad "context: no account: $(ctx)"
[[ -z $(OP_SERVICE_ACCOUNT_TOKEN=x ctx) ]] && ok "context: service account is enough" || bad "context: service account: $(OP_SERVICE_ACCOUNT_TOKEN=x ctx)"
printf '#!/bin/bash\necho "URL EMAIL USER ID"\n' > "$bin/op"
[[ -z $(ctx) ]] && ok "context: silent when op has an account" || bad "context: account: $(ctx)"
cp "$dir/.env.op" "$bin/"
grep -q "DB_PASSWORD, API_TOKEN" <<<"$(ctx)" && ok "context: lists .env.op names" || bad "context: names: $(ctx)"
rm -rf "$bin"
exit $fail
