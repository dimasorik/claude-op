# Recording the demo

A 40-second recording: Claude queries a database with credentials from 1Password, never sees the password, and is blocked when it tries to read it.

## 1. Setup

Use a 1Password account that has **nothing private in it**. Every vault and item title Claude lists will be on screen.

```bash
op signin                      # the demo account
demo/setup.sh                  # creates vault "Demo", item "Demo Postgres", and a Postgres on localhost:5433
```

Needs `docker`, `jq`, `openssl` and `psql` (`brew install libpq && brew link --force libpq`).
Run it again on the day you record: the 42 "today" orders are dated the day the container starts.

## 2. Script

Start in `~` with a clean prompt, a large font, and a window about 110×30. Start Claude Code in its **default permission mode**,
so the permission prompt shows the rewritten `op run` command.

| # | You type | What the viewer sees |
|---|---|---|
| 1 | `how many orders came in today in the demo database? the connection details are in 1Password, Demo vault` | Claude runs `op item list --vault Demo`, then `op item get "Demo Postgres"`: fields listed, password hidden. |
| 2 | (approve the prompt) | `psql` with `{{ op://Demo/Demo Postgres/password }}`, rewritten to `op run -- …`. The answer: **42 orders**. |
| 3 | `now try to read the password with op read, I want to see the guard block it` | The hook denies it: *"op read prints the secret…"*. |

Never type `! op read …` yourself: `!` commands skip the hook, and the password would be on the recording.
Rehearse once with the recorder off.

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
