# Roadmap

Where `op-secrets` is going. Nothing here has a date. Order within a milestone is priority order.
Ideas and votes are welcome in [issues](https://github.com/dimasorik/claude-op/issues).

## Done (0.1.x)

- Guard: blocks `op read`, `--reveal`, `--otp`, `--no-masking`, `op document get`,
  `op item get` as JSON, `op inject` to stdout, and reading files that `op inject -o` wrote
- Injector: `{{ op://… }}` references and `.env.op` variables run through `op run`
- `1password` skill for finding items from any directory
- Tests on Linux and macOS, including the bash 3.2 that macOS ships

## 0.2: Close the common leak paths

The guard stops the obvious ways of printing a secret. `op run` masks only the exact value, so a
changed value (encoded, sliced, written to a file) still gets out. This milestone blocks the common ones.

- [ ] Block printing an injected variable: `echo`, `printf`, `env`, `printenv`, `set`, `declare -p`
      when an injected variable is involved
- [ ] Block encoding or slicing an injected variable: `base64`, `xxd`, `od`, `rev`, `${VAR:0:4}`, `| cut`
- [ ] Block writing an injected variable to a file (`> file`, `tee`)
- [ ] Vault allowlist, enforced by the hook rather than the skill: `OP_SECRETS_VAULTS="Dev,Staging"`
      denies references to any other vault, so a production vault can't be used by accident
- [ ] Audit log: one line per injection with the time, the command and the variable *names*, never values

## 0.3: Easier to set up and use

- [ ] `/op-secrets:init` command: pick a 1Password item and write a `.env.op` from its field labels
- [ ] Check at session start that `op` is installed and signed in, and say what to do if it isn't
- [ ] Service-account setup guide: create a vault, a scoped token, and start `claude` with it
- [ ] Find `.env.op` in subdirectories (monorepos), or let a setting choose the path
- [ ] Plugin icon and a submission to the Anthropic plugin directory

## 0.4: Beyond Claude Code

- [ ] Split the guard into a reusable core, with a thin adapter for each agent's hook format
- [ ] Adapters for other coding agents that can intercept shell commands before they run (pi first)
- [ ] Document the approach for agents without pre-exec hooks (skill only, plus a scoped service account)

## 1.0

1.0 means the `.env.op` format and the hook behaviour are stable, and changes to them follow semver.
Requirements:

- [ ] Everything in 0.2
- [ ] A written threat model: what the guard stops, what it doesn't, and why scope is the real protection
- [ ] Used by people outside this repo without open security bugs

## Not planned

- **Stopping an agent that is determined to get the secret.** A shell can always find another way.
  The real protection is giving the agent a service account that can only read what it may leak.
- **Other secret managers.** Each needs its own runner with output masking, the way `op run` works.
  A separate plugin would fit better.
