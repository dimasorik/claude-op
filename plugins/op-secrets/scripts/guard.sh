#!/usr/bin/env bash
# PreToolUse hook for Bash, Read and Grep.
# 1. Denies commands that would print a 1Password secret into the transcript,
#    including reading files that `op inject -o` wrote.
# 2. Wraps commands that use secrets in `op run`, so values are injected and masked:
#    - inline references: {{ op://vault/item/field }} anywhere in the command
#    - $VARS defined in the project's .env.op file
# Optional: OP_SECRETS_VAULTS="Dev,Staging" allows only those vaults. Every decision goes to an audit log (names, never values).
set -euo pipefail
input=$(cat)
cmd=$(jq -r '.tool_input.command // ""' <<<"$input")
path=
cwd=$(jq -r '.cwd // "."' <<<"$input")
envfile="${CLAUDE_PROJECT_DIR:-$cwd}/.env.op"
# Absolute paths of files written by `op inject -o`; kept across sessions, like the files.
state="${OP_SECRETS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/claude-op/injected}"
log="${OP_SECRETS_LOG:-${XDG_STATE_HOME:-$HOME/.local/state}/claude-op/audit.log}"

# audit <event> <detail>: time, session, event, detail, command. Commands hold references and $NAMES, never values.
audit() {
  { mkdir -p "$(dirname "$log")" && printf '%s\t%s\t%s\t%s\t%s\n' "$(date -u +%FT%TZ)" "$(jq -r '.session_id // "-"' <<<"$input")" \
    "$1" "$2" "$(printf '%s' "${cmd:-$path}" | tr '\n\t' '  ')" >>"$log"; } 2>/dev/null || true
}
deny() {
  audit deny "$1"
  jq -n --arg r "$1" '{systemMessage:("🔒 1Password guard blocked this command: " + $r),
    hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
  exit 0
}
has() { grep -Eq -- "$1" <<<"$cmd"; }
# POSIX single-quote for bash and zsh. sed, not ${1//\'/…}: bash 3.2 (macOS /bin/bash) mangles that.
q() { local s; s=$(printf '%s' "$1" | sed "s/'/'\\\\''/g"); printf "'%s'" "$s"; }
names_of() { grep -Eo '^[[:space:]]*(export[[:space:]]+)?[A-Za-z_][A-Za-z0-9_]*=' "$1" | sed -E 's/^[[:space:]]*(export[[:space:]]+)?//; s/=$//'; }
# argval <flags> <text>: value of the last such flag (-o x, --out-file=x, -o "x y")
argval() { sed -nE "s/.*(^|[[:space:]])($1)(=|[[:space:]]+)(\"([^\"]*)\"|'([^']*)'|([^[:space:]]+)).*/\5\6\7/p" <<<"$2"; }
abs() { local p="$1"; [[ "$p" == /* ]] || p="$cwd/$p"; p="${p//\/.\//\/}"; printf '%s' "$p"; }
injected_msg="This file was written by op inject and contains secret values. Don't read it; only pass it to the program that needs it."

# Read / Grep tools: block files written by op inject.
if [[ "$(jq -r '.tool_name // "Bash"' <<<"$input")" != Bash ]]; then
  path=$(jq -r '.tool_input.file_path // .tool_input.path // ""' <<<"$input")
  [[ -n "$path" && -f "$state" ]] && grep -qxF -- "$(abs "$path")" "$state" && deny "$injected_msg"
  exit 0
fi

# 1. Never let a command print a secret value.
# Check only real `op` invocations: from an `op` command word to the end of its command segment.
# An `op` word counts at a segment start, after a backtick, after VAR=x, after a wrapper (sudo, env…),
# or inside quotes that run as code (`sh -c '…'`, `eval "…"`). Other quoted text, like a commit message, is not a command.
# shortcut: quotes run remotely (`ssh host 'op read …'`) are not checked.
wrappers='sudo|env|exec|command|xargs|time|nohup'
opword="(^|\`|(-c|eval)[[:space:]]+[\"']|($wrappers)[[:space:]]+)[[:space:]]*([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+)*op([[:space:]].*|$)"
op_lines=$(tr ';&|()' '\n\n\n\n\n' <<<"$cmd" | grep -oE "$opword" || true)
files="" # env files and templates that op will resolve; their vaults are checked
hint='Write the reference inline as {{ op://vault/item/field }} (or use a $VAR from .env.op) and the hook injects it with op run.'
while IFS= read -r l; do
  [[ -z "$l" ]] && continue
  on() { grep -Eq -- "$1" <<<"$l"; }
  on 'op[[:space:]]+read([[:space:]]|$)' && deny "op read prints the secret. $hint"
  on '(^|[[:space:]])--(reveal|no-masking|otp)' && deny "--reveal / --no-masking / --otp would show secret values to the agent. $hint"
  on 'op[[:space:]]+document[[:space:]]+get' && deny "op document get prints the document. Use op inject -i <tpl> -o <file> or op run."
  # Verified with op 2.32: JSON output of item get contains concealed values in full; human-readable output hides them.
  # JSON comes from --format json, or OP_FORMAT=json (prefix, export in this command, or Claude's own environment).
  if on 'op[[:space:]]+item[[:space:]]+get'; then
    json=$(tr '[:upper:]' '[:lower:]' <<<"$cmd")
    if grep -Eq -- "--format[= ]+['\"]?json|op_format=['\"]?json" <<<"$json" \
      || { [[ "$(tr '[:upper:]' '[:lower:]' <<<"${OP_FORMAT:-}")" == json ]] && ! on '--format[= ]+human-readable'; }; then
      deny "op item get with JSON output includes secret values. Use plain op item get (add --format human-readable if OP_FORMAT=json is set) to see field labels."
    fi
  fi
  on 'op[[:space:]]+inject' && ! on '(^|[[:space:]])(-o|--out-file)' && deny "op inject without -o prints secrets. Use op inject -i <tpl> -o <file>."
  f=$(argval '--env-file' "$l"); on 'op[[:space:]]+run' && [[ -n "$f" ]] && files+="$(abs "$f")"$'\n'
  f=$(argval '-i|--in-file' "$l"); on 'op[[:space:]]+inject' && [[ -n "$f" ]] && files+="$(abs "$f")"$'\n'
  if on 'op[[:space:]]+inject'; then # remember the output file so reading it can be blocked
    out=$(argval '-o|--out-file' "$l")
    if [[ -n "$out" ]]; then
      mkdir -p "$(dirname "$state")"
      grep -qxF -- "$(abs "$out")" "$state" 2>/dev/null || { abs "$out"; echo; } >>"$state"
    fi
  fi
done <<<"$op_lines"

# Reading a file that op inject wrote, with a common reader or an input redirect.
if [[ -f "$state" ]]; then
  readers='(^|[[:space:]/;&|(`])(cat|less|more|head|tail|grep|egrep|rg|ag|bat|strings|xxd|od|hexdump|base64|awk|sed|cut|sort|uniq|diff|nl|tac|cp|mv|scp|rsync|curl|jq|yq|vi|vim|nano|python3?|node|ruby|perl)([[:space:]]|$)'
  while IFS= read -r p; do
    [[ -z "$p" ]] && continue
    rel="${p#"$cwd"/}"
    for form in "$p" "$rel"; do
      re=$(sed 's/[][\.*^$+?(){}|/]/\\&/g' <<<"$form")
      # the path as a whole word: start, space, quote, = or ./ before it; space, quote or separator after it
      has "(^|[[:space:]'\"=<]|\\./)${re}([[:space:]'\";|&)]|$)" || continue
      has "$readers" || has "<[[:space:]]*['\"]?(\\./)?${re}" && deny "$injected_msg"
    done
  done <"$state"
fi

# 2. Don't print, transform or dump a secret. op run masks only the exact value in output, so a changed value
#    (base64, a slice) or one written to a file gets out; and nothing masks Claude's own OP_SERVICE_ACCOUNT_TOKEN.
# shortcut: interpreters (python -c, node -e) and other programs writing a secret to a file are not caught;
#           scope (a service account limited to dev vaults) is the real protection.
oprun=$(grep -Eq 'op[[:space:]]+run' <<<"$op_lines" && echo 1 || true)
projnames=$( { [[ -f "$envfile" ]] && names_of "$envfile"; } | paste -sd'|' -) || true
envused=$( [[ -n "$projnames" ]] && has "\\\$\\{?($projnames)([^[:alnum:]_]|$)" && echo 1 || true)
[[ -n "$envused" ]] && files+="$envfile"$'\n'
names=$( { [[ -n "$projnames" ]] && tr '|' '\n' <<<"$projnames"
  while IFS= read -r f; do [[ -f "$f" ]] && names_of "$f"; done <<<"$files"
  grep -oE "[A-Za-z_][A-Za-z0-9_]*=[\"']?op://" <<<"$cmd" | sed 's/=.*//'
  echo 'OP_SERVICE_ACCOUNT_TOKEN|OP_CONNECT_TOKEN|OP_SESSION_[A-Za-z0-9_]+|OP_REF_[0-9]+'; } | sort -u | paste -sd'|' -) || true
sec='(\$\{?('"$names"')([^[:alnum:]_]|$)|\{\{[[:space:]]*op://)'
cw="(^|\`|(-c|eval)[[:space:]]+[\"']|($wrappers|--)[[:space:]]+)[[:space:]]*([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+)*"
print_msg="Printing a secret, or writing it to a file, would let you see it. Pass the variable straight to the program that needs it; for a config file use op inject -i <tpl> -o <file>."
has '\$\{#('"$names"')\}|\$\{('"$names"')(:([0-9$(]|[[:space:]]+-?[0-9])|//?|%%?|##?|\^\^?|,,?|@|\[)' \
  && deny "Slicing or changing a secret (\${VAR:0:4}, \${VAR//a/b}, \${#VAR}) gets around op run's masking. Use the whole value."
has "$sec" && has "${cw}(cat|tee)[^|]*<<-?[[:space:]]*[A-Za-z_]" && deny "$print_msg"
while IFS= read -r s; do
  seg() { grep -Eq -- "$1" <<<"$s"; }
  seg "$sec" || continue
  seg "${cw}(echo|printf|print|cat|tee)([[:space:]]|$)" && deny "$print_msg"
  seg "${cw}(base64|base32|basenc|xxd|od|hexdump|rev|tr|fold|cut|sed|awk|iconv|uuencode|gzip|bzip2|xz|zstd|openssl)([[:space:]]|$)" \
    && deny "Encoding or transforming a secret gets around op run's masking. Pass the variable straight to the program that needs it."
done < <(tr ';&|()' '\n\n\n\n\n' <<<"$cmd")
if [[ -n "$oprun" || -n "${OP_SERVICE_ACCOUNT_TOKEN:-}${OP_CONNECT_TOKEN:-}" ]] || has "$sec" || compgen -v OP_SESSION_ >/dev/null; then
  end="[[:space:]]*[\"'\`]?[[:space:]]*(>.*)?$" # nothing after the command but a closing quote or a redirect
  dump="${cw}(printenv([[:space:]]|$)|env([[:space:]]+-[[:alnum:]-]+)*$end|set$end|(export|declare|typeset|readonly)([[:space:]]+-[[:alnum:]]+)*$end)|/proc/[^[:space:]]*/environ"
  tr ';&|()' '\n\n\n\n\n' <<<"$cmd" | grep -Eq -- "$dump" \
    && deny "Listing environment variables would print secrets. Print only the names you need, without values, or skip it."
fi

# 3. Vault allowlist: OP_SECRETS_VAULTS="Dev,Staging" (names or IDs, any case) denies references to any other vault.
if [[ -n "${OP_SECRETS_VAULTS:-}" ]] && { [[ -n "$op_lines" || -n "$envused" ]] || has '\{\{[[:space:]]*op://'; }; then
  lower() { tr '[:upper:]' '[:lower:]'; }
  allowed=",$(sed -E 's/[[:space:]]*,[[:space:]]*/,/g; s/^[[:space:]]+|[[:space:]]+$//g' <<<"$OP_SECRETS_VAULTS" | lower),"
  while IFS= read -r v; do
    [[ -z "$v" || "$allowed" == *",$(lower <<<"$v"),"* ]] && continue
    deny "Vault \"$v\" is not in OP_SECRETS_VAULTS ($OP_SECRETS_VAULTS). Don't use it, and don't look for a way around this; ask the user."
  done < <( { printf '%s\n' "$cmd"; while IFS= read -r f; do [[ -f "$f" ]] && cat "$f"; done <<<"$files"; } \
    | grep -oE 'op://[^/]+' | sed 's|^op://||' | sort -u)
fi

# 4. Already under op run: leave it alone.
[[ -n "$oprun" ]] && { audit run "op run written by the agent"; exit 0; }

# Inline references -> OP_REF_n variables set in op run's environment.
prefix=""; n=0; used=() # used: names shown to the user, never values
while IFS= read -r m; do
  [[ -z "$m" || "$cmd" != *"$m"* ]] && continue # empty, or a duplicate already replaced
  n=$((n + 1))
  ref=$(sed -E 's/^\{\{[[:space:]]*//; s/[[:space:]]*\}\}$//' <<<"$m")
  prefix+="OP_REF_$n=$(q "$ref") "; used+=("$ref")
  cmd=${cmd//"$m"/\$\{OP_REF_$n\}}
done < <(grep -oE '\{\{[[:space:]]*op://[^}]+\}\}' <<<"$cmd" || true)

# .env.op variables used as $VAR or ${VAR}.
envarg=""
if [[ -n "$envused" ]]; then
  while IFS= read -r v; do
    [[ -n "$v" ]] && has "\\\$\\{?${v}([^[:alnum:]_]|$)" && { envarg="--env-file=$(q "$envfile") "; used+=("\$$v"); }
  done < <(names_of "$envfile")
fi

[[ -z "$prefix$envarg" ]] && exit 0
wrapped="${prefix}op run ${envarg}-- bash -c $(q "$cmd")"
# No permissionDecision: the rewritten command still goes through normal permission checks.
names_used=$(IFS=,; echo "${used[*]}" | sed 's/,/, /g')
audit inject "$names_used"
msg="🔑 1Password: injecting $names_used with op run (values masked)"
jq --arg c "$wrapped" --arg m "$msg" '{systemMessage:$m, hookSpecificOutput:{hookEventName:"PreToolUse",updatedInput:(.tool_input + {command:$c})}}' <<<"$input"
