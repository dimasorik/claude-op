# Changelog

## 0.1.5 — 2026-12-15

### Added
- Files written by `op inject -o` are remembered (`~/.local/state/claude-op/injected`), and reading them is blocked:
  with the Read and Grep tools, and with common readers in Bash (`cat`, `head`, `grep`, `less`, `cp`, `python`, `< file`…).

### Changed
- Verified that `op item get` JSON output contains concealed values in full, so the block stays; it now also catches
  `--format=JSON`, `OP_FORMAT=json` in the command, and `OP_FORMAT=json` in Claude's environment.

### Fixed
- Commands with a single quote broke when wrapped in `op run` on macOS's built-in bash 3.2.
- Quoted text that starts with an `op` command, such as a commit message, is no longer treated as a command.
  Quotes still count when they run as code: `sh -c '…'`, `eval "…"`.

### Changed
- CI also runs on macOS, with the system bash 3.2.

## 0.1.4 — 2026-12-15

### Added
- A visible line when the hook injects secrets (it names the variables or references, never values) and when it blocks a command.

## 0.1.3 — 2026-12-15

### Fixed
- Sign-in check uses `op vault list` instead of `op whoami`, which reports "not signed in" with desktop app integration.

## 0.1.2 — 2026-12-15

### Changed
- Skill: when the project's `.env.op` already has the needed variables, use them and skip looking up items in 1Password.

### Added
- Demo project `demo/shop` and recording script.

## 0.1.1 — 2026-12-15

### Fixed
- The guard no longer blocks commands that only mention blocked flags, such as commit messages or `grep -- --reveal`.

## 0.1.0 — 2026-12-15

First release: guard hook, `op run` injector for `{{ op://… }}` references and `.env.op` variables, session-start context, and the `1password` skill.
