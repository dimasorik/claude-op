#!/usr/bin/env bash
# SessionStart hook: tell the agent which .env.op secret variables exist (names only, never values).
# Also says when op can't work, so Claude tells the user what to fix instead of failing later.
# `op whoami` is no use here: with the desktop app it reports "not signed in" until the first
# Touch ID prompt, so only check that op exists and knows an account (neither prompts).
if ! command -v op >/dev/null 2>&1; then
  echo "op-secrets: the 1Password CLI (op) is not installed, so 1Password secrets can't be used. If the user asks for one, tell them to install it: https://developer.1password.com/docs/cli/get-started/"
elif [[ -z ${OP_SERVICE_ACCOUNT_TOKEN:-} && -z ${OP_CONNECT_TOKEN:-} ]] && [[ -z $(op account list 2>/dev/null) ]]; then
  echo "op-secrets: the 1Password CLI has no account. If the user asks for a secret, tell them to turn on 1Password app > Settings > Developer > Integrate with 1Password CLI, or run \`op account add\`, or start claude with OP_SERVICE_ACCOUNT_TOKEN set."
fi
envfile="${CLAUDE_PROJECT_DIR:-$PWD}/.env.op"
[[ -f "$envfile" ]] || exit 0
vars=$(grep -Eo '^[[:space:]]*(export[[:space:]]+)?[A-Za-z_][A-Za-z0-9_]*=' "$envfile" | sed -E 's/^[[:space:]]*(export[[:space:]]+)?//; s/=$//' | paste -sd, -)
cat <<MSG
1Password secrets from .env.op are available to Bash commands as environment variables: ${vars//,/, }.
Reference them as \$NAME in a command; the op-secrets hook wraps the command in \`op run\` and masks the values in output.
Never try to print, echo, encode or copy a secret value. To add a secret, add NAME=op://vault/item/field to .env.op.
MSG
