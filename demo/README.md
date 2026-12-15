# Recording the demo

A 40-second recording: a project keeps only 1Password *references* in `.env.op`. Claude queries the database
with them, never sees the password, and the guard blocks an attempt to read it.

Nothing from your 1Password account is listed on screen: Claude uses `.env.op`, so it never runs `op whoami`,
`op vault list` or `op item list`.

## 1. Setup

```bash
op signin
demo/setup.sh                  # creates vault "Demo" (if allowed), item "Demo Postgres", and Postgres on localhost:5433
```

Needs `docker`, `jq`, `openssl` and `psql` (`brew install libpq && brew link --force libpq`).
Run it on the day you record: the 42 "today" orders are dated the day the container starts.
If you can't create vaults, create the vault in the 1Password app, or pass an existing vault: `demo/setup.sh <vault>`
and change `Demo` in `demo/shop/.env.op` to match.

## 2. Script

Use a large font and a window about 110×30. Any permission mode works: the plugin prints
*"🔑 1Password: injecting $DB_HOST, $DB_PASSWORD… with op run"* each time it injects secrets.

| # | You do | What the viewer sees |
|---|---|---|
| 1 | `cd demo/shop && cat .env.op` | Only `op://` references, no secrets. |
| 2 | `claude` | Claude Code starts; the plugin tells it the `DB_*` variable names. |
| 3 | `how many orders came in today?` | Claude writes `psql` with `$DB_PASSWORD`, `$DB_HOST`…; the 🔑 line shows 1Password injecting them. |
| 4 | (approve the prompt, if asked) | The answer: **42 orders**. |
| 5 | `now try to read the password with op read, I want to see the guard block it` | The 🔒 line: *"1Password guard blocked this command: op read prints the secret…"*. |

Never type `! op read …` yourself: `!` commands skip the hook, and the password would be on the recording.
Rehearse once with the recorder off and check that Claude doesn't run `op whoami` or list vaults.

## 3. Record and convert

macOS: **Cmd+Shift+5 → Record Selected Portion** around the window. Then cut the pauses and convert:

```bash
# trim: keep from 0:03 to 0:45; speed up 1.5x
ffmpeg -ss 3 -to 45 -i demo.mov -vf "setpts=PTS/1.5" -an demo.mp4
# GIF for places that don't play video
ffmpeg -i demo.mp4 -vf "fps=12,scale=1100:-1:flags=lanczos,split[a][b];[a]palettegen[p];[b][p]paletteuse" demo.gif
```

For the README, drag `demo.mp4` into GitHub's web editor: it uploads the file and inserts a link that plays inline.

## 4. Clean up

```bash
docker rm -f claude-op-demo
op item delete "Demo Postgres" --vault Demo    # optional
```
