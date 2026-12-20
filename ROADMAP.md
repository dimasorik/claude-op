# Roadmap

Where `op-secrets` is going. Nothing here has a date. Order within a milestone is priority order.
Ideas and votes are welcome in [issues](https://github.com/dimasorik/claude-op/issues).

## Done (0.1.x)

- Guard: blocks `op read`, `--reveal`, `--otp`, `--no-masking`, `op document get`,
  `op item get` as JSON, `op inject` to stdout, and reading files that `op inject -o` wrote
- Injector: `{{ op://… }}` references and `.env.op` variables run through `op run`
- `1password` skill for finding items from any directory
- Tests on Linux and macOS, including the bash 3.2 that macOS ships

## Done (0.2): Close the common leak paths

`op run` masks only the exact value, so a changed value (encoded, sliced, written to a file) got out.

- [x] Block printing a secret variable (`echo`, `printf`, `cat`, `tee`, heredocs) and listing the environment
      (`env`, `printenv`, `set`, `export -p`), including Claude's own `OP_SERVICE_ACCOUNT_TOKEN`
- [x] Block encoding, transforming or slicing a secret: `base64`, `xxd`, `tr`, `sed`, `${VAR:0:4}`, `${#VAR}`
- [x] Block writing a secret to a file with those commands
- [x] Vault allowlist, enforced by the hook rather than the skill: `OP_SECRETS_VAULTS="Dev,Staging"`
- [x] Audit log: one line per injection, `op run` and block, with variable *names*, never values
- [ ] Still open: programs that write a secret by themselves, and scripts in `python -c` / `node -e`.
      Catching these without blocking normal work needs a different approach; ideas welcome

## 0.3: Easier to set up and use

- [ ] `/op-secrets:init` command: pick a 1Password item and write a `.env.op` from its field labels
- [x] Check at session start that `op` is installed and has an account, and say what to do if it isn't
- [x] Service-account setup guide: create a vault, a scoped token, and start `claude` with it
- [ ] Find `.env.op` in subdirectories (monorepos), or let a setting choose the path
- [ ] Plugin icon and a submission to the Anthropic plugin directory

## 0.4: Beyond Claude Code

- [ ] Split the guard into a reusable core, with a thin adapter for each agent's hook format
- [ ] Adapters for other coding agents that can intercept shell commands before they run (pi first)
- [ ] Document the approach for agents without pre-exec hooks (skill only, plus a scoped service account)

## 1.0

1.0 means the `.env.op` format and the hook behaviour are stable, and changes to them follow semver.
Requirements:

- [x] Everything in 0.2
- [ ] A written threat model: what the guard stops, what it doesn't, and why scope is the real protection
- [ ] Used by people outside this repo without open security bugs

## Not planned

- **Stopping an agent that is determined to get the secret.** A shell can always find another way.
  The real protection is giving the agent a service account that can only read what it may leak.
- **Other secret managers.** Each needs its own runner with output masking, the way `op run` works.
  A separate plugin would fit better.
