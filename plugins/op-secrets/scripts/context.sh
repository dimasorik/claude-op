#!/usr/bin/env bash
# SessionStart hook: tell the agent which .env.op secret variables exist (names only, never values).
envfile="${CLAUDE_PROJECT_DIR:-$PWD}/.env.op"
[[ -f "$envfile" ]] || exit 0
vars=$(grep -Eo '^[[:space:]]*(export[[:space:]]+)?[A-Za-z_][A-Za-z0-9_]*=' "$envfile" | sed -E 's/^[[:space:]]*(export[[:space:]]+)?//; s/=$//' | paste -sd, -)
cat <<MSG
1Password secrets from .env.op are available to Bash commands as environment variables: ${vars//,/, }.
Reference them as \$NAME in a command; the op-secrets hook wraps the command in \`op run\` and masks the values in output.
Never try to print, echo, encode or copy a secret value. To add a secret, add NAME=op://vault/item/field to .env.op.
MSG
