#!/usr/bin/env bash
# PreToolUse(Bash) hook.
# 1. Denies commands that would print a 1Password secret into the transcript.
# 2. Wraps commands that use secrets in `op run`, so values are injected and masked:
#    - inline references: {{ op://vault/item/field }} anywhere in the command
#    - $VARS defined in the project's .env.op file
set -euo pipefail
input=$(cat)
cmd=$(jq -r '.tool_input.command // ""' <<<"$input")
envfile="${CLAUDE_PROJECT_DIR:-$(jq -r '.cwd // "."' <<<"$input")}/.env.op"

deny() {
  jq -n --arg r "$1" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
  exit 0
}
has() { grep -Eq -- "$1" <<<"$cmd"; }
q() { printf "'%s'" "${1//\'/\'\\\'\'}"; } # POSIX single-quote, works in bash and zsh

# 1. Never let a command print a secret value.
op='(^|[^[:alnum:]_-])op[[:space:]]+'
hint='Write the reference inline as {{ op://vault/item/field }} (or use a $VAR from .env.op) and the hook injects it with op run.'
has "${op}read([[:space:]]|$)" && deny "op read prints the secret. $hint"
has '--reveal|--no-masking|--otp' && deny "--reveal / --no-masking / --otp would show secret values to the agent. $hint"
has "${op}document[[:space:]]+get" && deny "op document get prints the document. Use op inject -i <tpl> -o <file> or op run."
# shortcut: assumes JSON output of item get includes concealed values; relax if verified otherwise.
has "${op}item[[:space:]]+get" && has '--format[= ]+json' && deny "op item get --format json can include secret values. Use plain op item get to see field labels."
has "${op}inject" && ! has '(^|[[:space:]])(-o|--out-file)' && deny "op inject without -o prints secrets. Use op inject -i <tpl> -o <file>."

# 2. Already under op run: leave it alone.
has "${op}run" && exit 0

# Inline references -> OP_REF_n variables set in op run's environment.
prefix=""; n=0
while IFS= read -r m; do
  [[ -z "$m" || "$cmd" != *"$m"* ]] && continue # empty, or a duplicate already replaced
  n=$((n + 1))
  ref=$(sed -E 's/^\{\{[[:space:]]*//; s/[[:space:]]*\}\}$//' <<<"$m")
  prefix+="OP_REF_$n=$(q "$ref") "
  cmd=${cmd//"$m"/\$\{OP_REF_$n\}}
done < <(grep -oE '\{\{[[:space:]]*op://[^}]+\}\}' <<<"$cmd" || true)

# .env.op variables used as $VAR or ${VAR}.
envarg=""
if [[ -f "$envfile" ]]; then
  while IFS= read -r v; do
    [[ -n "$v" ]] && has "\\\$\\{?${v}([^[:alnum:]_]|$)" && { envarg="--env-file=$(q "$envfile") "; break; }
  done < <(grep -Eo '^[[:space:]]*(export[[:space:]]+)?[A-Za-z_][A-Za-z0-9_]*=' "$envfile" | sed -E 's/^[[:space:]]*(export[[:space:]]+)?//; s/=$//')
fi

[[ -z "$prefix$envarg" ]] && exit 0
wrapped="${prefix}op run ${envarg}-- bash -c $(q "$cmd")"
# No permissionDecision: the rewritten command still goes through normal permission checks.
jq --arg c "$wrapped" '{hookSpecificOutput:{hookEventName:"PreToolUse",updatedInput:(.tool_input + {command:$c})}}' <<<"$input"
