---
name: 1password
description: Use credentials stored in 1Password (database passwords, API tokens, connection details) in shell commands without ever seeing the secret values. Use when the user asks to connect to a database, call an API, or run anything that needs a password or token that lives in 1Password, from any directory.
when_to_use: >-
  Requests like "check the dev database", "query staging Postgres, creds are in 1Password",
  "call the Stripe API with our test key", "look up the connection details in 1Password and connect".
argument-hint: "[what to do, e.g. count users in the dev database]"
allowed-tools: Bash(op vault list*) Bash(op item list*) Bash(op item get *)
---

# Using 1Password secrets without seeing them

Secret values must never enter this conversation. You work with **secret references** only;
the op-secrets plugin's hook injects the real values at run time with `op run` and masks them in output.

A reference looks like `op://<vault>/<item>/<field>` (or `op://<vault>/<item>/<section>/<field>`).
Put it in a Bash command as `{{ op://<vault>/<item>/<field> }}`, inside double quotes or unquoted, never inside single quotes:

```bash
PGPASSWORD="{{ op://Dev/Dev Postgres/password }}" psql -h "{{ op://Dev/Dev Postgres/server }}" -U "{{ op://Dev/Dev Postgres/username }}" -d app -c "select count(*) from users"
```

The hook rewrites this to `OP_REF_1='op://…' … op run -- bash -c '…'` before it runs. You will see the rewritten command; that is expected.

## Steps

0. **Project secrets first.** If you were told at session start that `.env.op` variables exist and they cover
   what the task needs, just use them as `$NAME` in the command (the hook wraps it in `op run`) and skip steps 1–3.
   Do not run `op vault list` or `op item list` in that case.
1. **Check sign-in.** Run `op vault list` (it also triggers the desktop app's unlock prompt). Don't use `op whoami`:
   with desktop app integration it reports "not signed in" until another command has unlocked op.
   If `op vault list` fails, stop and ask the user to unlock the 1Password app or run `! op signin`.
2. **Find the item.** Use the words from the request ("dev", "postgres", "staging") and the vaults from step 1:
   - `op item list --vault <vault>` or `op item list | grep -i <word>`; add `--categories Database` for databases.
   If several items match and the choice matters (dev vs prod), ask the user which one.
3. **Read field labels.** `op item get "<item>" --vault <vault>`. Concealed fields print as hidden; that is fine,
   you only need the labels. Typical Database item labels: `server`, `port`, `database`, `username`, `password`.
4. **Run the command** with `{{ op://… }}` references for every value from the item (use references for the
   non-secret fields too, so nothing is copied by hand). Use the vault and item names exactly as listed, or their IDs.
5. **Report the result.** If a value shows as `<concealed by 1Password>` in output, the masking worked.

## Rules

- Never run `op read`, `op item get --reveal`, `--otp`, `--format json` on items, or `op run --no-masking`. The hook blocks them;
  do not look for a way around it, such as encoding, echoing or writing a secret to a file.
- Never print, encode, slice or copy a secret variable, or list the environment (`env`, `printenv`) in a command
  that has secrets. Pass `$NAME` straight to the program that needs it. For a config file, use `op inject -i <tpl> -o <file>`.
- If the hook says a vault is not in `OP_SECRETS_VAULTS`, stop and ask the user. Don't use another vault or reference instead.
- Never ask the user to paste a secret into the chat.
- Prefer read-only work. Before writing to or changing anything whose item or vault looks like production, ask the user.
- If the client tool (psql, mysql, mongosh, redis-cli, curl…) is missing, say so; do not install it without asking.
- For a project that uses the same secrets often, suggest a committed `.env.op` file with `NAME=op://…` lines.
  The hook then wraps any command that uses `$NAME`.
