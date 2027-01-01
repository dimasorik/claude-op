# Contributing

Thanks for helping. Bug reports, false positives ("the guard blocked a harmless command") and
bypasses ("this command printed a secret") are the most useful contributions.

## Reporting

- **Bug or false positive:** open an [issue](https://github.com/dimasorik/claude-op/issues/new/choose) with the exact
  command and what the hook did (blocked, wrapped, or let it through).
- **A way to see a secret value:** see [SECURITY.md](SECURITY.md).
- **Never paste real secret values**, tokens or private vault and item names into an issue. Use made-up ones.

## Changing code

1. Fork, then create a branch from `main`.
2. Add a test to `tests/guard.test.sh` for the behaviour you change: `expect deny|wrap|pass '<command>'`.
   The tests use a fake `op`, so no 1Password account is needed.
3. Run the checks:

   ```bash
   tests/guard.test.sh                   # needs bash, jq; zsh is optional
   claude plugin validate .
   claude --plugin-dir plugins/op-secrets  # try it in a real session
   ```

4. Keep `guard.sh` working on macOS's built-in bash 3.2: no `${var//\'/…}` quoting tricks, no `declare -A`,
   no `mapfile`, no expanding an empty array under `set -u`. CI runs the tests with it.
5. Add a line to `CHANGELOG.md` under the next version, and open a pull request. CI must pass before merging.

Plugin version numbers follow [semver](https://semver.org). Every merge to `main` releases: a pull request that changes
the plugin carries the next version in `plugin.json` and its CHANGELOG entry (the next minor for a title that starts with
`feat`, else the next patch). CI's "Release version" step says which version it wants; the maintainer can add it for you.
Once that is on `main` and the tests pass, CI creates the tag and GitHub release.

## Scope

The plugin prevents *accidental* exposure; it can't stop an agent that is determined to get a secret (see the
security model in the README). A new check is worth adding when it catches something an agent would plausibly do,
without blocking common harmless commands. Some ideas are in [ROADMAP.md](ROADMAP.md).

By contributing you agree that your work is released under the [MIT license](LICENSE), and to follow the
[code of conduct](CODE_OF_CONDUCT.md).
