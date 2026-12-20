# claude-op

**Let Claude Code use your 1Password secrets without ever seeing them.**

![Claude Code queries a database with credentials from 1Password: .env.op holds only op:// references, and the plugin injects the values with op run](demo/demo.gif)

You ask *"check how many users signed up today in the dev database"*. Claude finds the
database item in 1Password, writes a command that refers to the password instead of
containing it, and 1Password's own `op run` injects the value when the command runs. The password
never appears in the conversation, in the transcript, or in the command output.

```text
You:    how many users signed up today in the dev database?

Claude: op item list --categories Database | grep -i dev
        op item get "Dev Postgres" --vault Dev            # labels only, password stays hidden
        PGPASSWORD="{{ op://Dev/Dev Postgres/password }}" psql -h "{{ op://Dev/Dev Postgres/server }}" ...

Hook:   OP_REF_1='op://Dev/Dev Postgres/password' ... op run -- bash -c 'PGPASSWORD="${OP_REF_1}" psql ...'
```

## What's inside

The `op-secrets` plugin has three parts:

| Part | Type | What it does |
|---|---|---|
| Guard | `PreToolUse` hook on Bash, Read and Grep | **Blocks** commands that would print a secret: `op read`, `--reveal`, `--otp`, `--no-masking`, `op document get`, `op item get --format json`, `op inject` without `-o`. Also blocks printing, encoding, slicing or dumping an injected variable, reading files that `op inject -o` wrote, and (optionally) vaults outside an allowlist. Logs every decision, without values. |
| Injector | same hook | **Rewrites** any command that uses `{{ op://vault/item/field }}`, or a `$VAR` from the project's `.env.op`, into an `op run` call. 1Password resolves the values in a subprocess and masks them in output. |
| `1password` skill | Skill | Teaches Claude how to find the right item (`op item list`, `op item get` labels) and write the reference. It works from any directory, including your home directory. |

Hooks run on every command, whatever the model decides, so the guard and the injector
don't depend on Claude following instructions. The skill only helps Claude find things.

## Requirements

- [Claude Code](https://code.claude.com)
- [1Password CLI](https://developer.1password.com/docs/cli/get-started/) (`op`) v2, signed in
  (desktop app integration or `op signin`), or a service account (see [Security](#security-model))
- `bash` and `jq`

## Install

In Claude Code:

```text
/plugin marketplace add dimasorik/claude-op
/plugin install op-secrets@claude-op
```

From your shell:

```bash
claude plugin marketplace add dimasorik/claude-op
claude plugin install op-secrets@claude-op
```

## Usage

### Ad hoc, from anywhere

Just ask. The skill starts on requests like *"connect to the staging DB, creds are in
1Password"*, or you can call it directly with `/op-secrets:1password <what to do>`.

You can also write references in commands yourself. Put them inside double quotes or leave them unquoted, never in single quotes:

```bash
curl -H "Authorization: Bearer {{ op://Dev/Stripe/credential }}" https://api.stripe.com/v1/balance
```

### Per project: `.env.op`

For secrets a project uses often, commit a `.env.op` file at the project root. It holds only references, never values:

```bash
DB_PASSWORD=op://Dev/Dev Postgres/password
STRIPE_KEY=op://Dev/Stripe/credential
```

Any Bash command that uses `$DB_PASSWORD` or `${STRIPE_KEY}` is wrapped in
`op run --env-file=.env.op`. At session start, Claude is told which variable names exist, and whether `op` is missing or has
no account, so it can tell you what to fix before a command fails.

## Configuration

Set these in the shell before you start `claude`. The hook reads Claude's environment.

| Variable | Default | What it does |
|---|---|---|
| `OP_SECRETS_VAULTS` | not set: all vaults | Comma-separated vault names or IDs, e.g. `Dev, Staging`. A command that would resolve a reference to any other vault is blocked: inline references, `.env.op`, `op run --env-file` files and `op inject` templates. |
| `OP_SECRETS_LOG` | `~/.local/state/claude-op/audit.log` | Audit log. One tab-separated line per decision: time, session, `inject`/`run`/`deny`, the variable names or the reason, and the command. Commands hold references and `$NAMES`, never values. Set it to `/dev/null` to turn the log off. |
| `OP_SECRETS_STATE` | `~/.local/state/claude-op/injected` | Files written by `op inject -o`, which can't be read back. |

## Security model

Read this before you rely on it.

- **It prevents accidental exposure. It does not stop an agent that is determined to get around it.** `op run`
  masks only the exact secret value in output. The guard therefore also blocks the common ways of changing or
  copying a value: printing it (`echo`, `printf`, `cat`, `tee`, a heredoc into a file), encoding or transforming it
  (`base64`, `xxd`, `tr`, `sed`…), slicing it (`${VAR:0:4}`, `${#VAR}`), and listing the environment (`env`,
  `printenv`, `export -p`). It also covers your own `OP_SERVICE_ACCOUNT_TOKEN`, which nothing masks.
  A program that writes the value somewhere by itself, or a script in `python -c`, still gets through.
- **The protection that actually holds is scope.** Give Claude a
  [service account](https://developer.1password.com/docs/service-accounts/) that can read only a vault of
  development secrets, not your personal account. Then the most that can leak is what's in that vault.
  See [Service account setup](#service-account-setup).
- Rewritten commands still go through your normal Claude Code permission prompts. You see the exact
  `op run …` command before it runs.

## Service account setup

Ten minutes, once. Afterwards Claude can read only the secrets you put in one vault.

1. **A vault for Claude.** Create a vault, for example `Claude Dev`, in the 1Password app or with
   `op vault create "Claude Dev"`. Put in it only the development secrets Claude should use: a local
   database password, a test API key. Your `.env.op` references then point at this vault
   (`op://Claude Dev/Dev Postgres/password`).

2. **A read-only service account for that vault**, with an expiry:

   ```sh
   op service-account create "Claude Code" --expires-in 90d --vault "Claude Dev:read_items"
   ```

   1Password shows the token **once**: save it at once as an item in a vault Claude can't read, for
   example your Private vault. Service accounts can never get your Personal, Private or Employee vault,
   and can't be changed later: to change the vaults, revoke it and create a new one. You can also
   create it on 1Password.com, in the Developer section.

3. **Start Claude with it.** Read the token from 1Password when you start `claude`, so it never sits in
   a file or your shell history, and add the vault allowlist as a second fence:

   ```sh
   OP_SERVICE_ACCOUNT_TOKEN="$(op read "op://Private/Claude Code/credential")" \
   OP_SECRETS_VAULTS="Claude Dev" claude
   ```

   Change the reference to where you saved the token in step 2. An alias such as `claude-dev` saves
   typing. With the token set, `op` uses the service account instead of the desktop app: no Touch ID
   prompts, and no access to anything outside `Claude Dev`.

4. **Check it.** Ask Claude "which 1Password vaults can you see?". It runs `op vault list`, which should
   show only `Claude Dev`. The guard also blocks any command that would print the token itself.

## Development

```bash
tests/guard.test.sh                       # hook tests; uses a fake `op`, no account needed
claude --plugin-dir plugins/op-secrets    # try local changes without installing
claude plugin validate .
```

To record a demo, see [demo/](demo/README.md). Planned work is in [ROADMAP.md](ROADMAP.md); to contribute, see [CONTRIBUTING.md](CONTRIBUTING.md).

Layout:

```text
.claude-plugin/marketplace.json     marketplace entry (this repo is the marketplace)
plugins/op-secrets/
  .claude-plugin/plugin.json
  hooks/hooks.json                  PreToolUse(Bash, Read, Grep) + SessionStart
  scripts/guard.sh                  guard and injector
  scripts/context.sh                session start: op check, .env.op variable names
  skills/1password/SKILL.md
tests/guard.test.sh
demo/                               demo database and recording script
```

## Related

- [cc-rex](https://github.com/dimasorik/cc-rex): Claude Code plugin that runs long commands in a Rex pane you can watch.
- [pi-rex](https://github.com/dimasorik/pi-rex): the same for the pi coding agent.
- [pi-mermaid](https://github.com/dimasorik/pi-mermaid): pi extension that draws Mermaid diagrams in the transcript.
- [java-dev-rex-plugins](https://github.com/dimasorik/java-dev-rex-plugins): Rex plugins to build Maven projects, manage Docker, and jump to any tab.

## License

[MIT](LICENSE)
