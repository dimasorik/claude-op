#!/usr/bin/env bash
# Tests for plugins/op-secrets/scripts/guard.sh. No 1Password account needed: a fake `op` is used.
# Run: tests/guard.test.sh
set -u
g="$(cd "$(dirname "$0")/.." && pwd)/plugins/op-secrets/scripts/guard.sh"
dir=$(mktemp -d); trap 'rm -rf "$dir"' EXIT
export OP_SECRETS_STATE="$dir/state"
printf 'DB_PASSWORD=op://dev/pg/password\nexport API_TOKEN=op://dev/stripe/token\n' > "$dir/.env.op"
# fake op: resolves nothing, drops its flags and runs the command after "--", like op run does
printf '#!/bin/bash\nwhile [[ $1 != -- ]]; do shift; done; shift; exec "$@"\n' > "$dir/op"; chmod +x "$dir/op"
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
[[ $(run 'echo $DB_PASSWORD' | jq -r .hookSpecificOutput.updatedInput.description) == x ]] && ok "keeps description" || bad "description lost"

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
[[ $(run 'echo "$DB_PASSWORD {{ op://Dev/X/y }}"' | jq -r .systemMessage) == *'op://Dev/X/y, $DB_PASSWORD'* ]] && ok "message names secrets" || bad "message: $(run 'echo $DB_PASSWORD' | jq -r .systemMessage)"
[[ $(run 'op read op://a/b/c' | jq -r .systemMessage) == *blocked* ]] && ok "message on block" || bad "no block message"

# Wrapped commands run correctly in bash and zsh (quotes, inline refs, duplicates, spaces in item names).
for sh in bash zsh; do
  command -v $sh >/dev/null || { echo "skip $sh (not installed)"; continue; }
  w=$(wrapped "echo 'it'\''s' \$DB_PASSWORD")
  [[ $(PATH="$dir:$PATH" DB_PASSWORD=s $sh -c "$w") == "it's s" ]] && ok "quoting ($sh)" || bad "quoting ($sh): $w"
  w=$(wrapped 'echo "{{ op://Dev/My DB/user }}:{{op://Dev/My DB/password}}@{{ op://Dev/My DB/user }}"')
  [[ $(PATH="$dir:$PATH" $sh -c "$w") == "op://Dev/My DB/user:op://Dev/My DB/password@op://Dev/My DB/user" ]] \
    && ok "inline refs ($sh)" || bad "inline refs ($sh): $w"
done
exit $fail
