# ags

**ags** (agent sessions) is `top` for your coding agents. One live view of every running agent session — [Claude Code](https://claude.com/claude-code), Antigravity (`agy`), and [opencode](https://opencode.ai) — showing what each is doing, which ones are waiting on you, and a key to jump straight to its terminal pane.

```
 Agent sessions    WAITING:1  working:2  done:1                      14:02:11

    STATE    PROJECT              PROF ACCT TURN    TODO  CTX   ACTIVITY
 ◆  WAITING  api-server           work alic 3m12s   2/5   84k   permission: Bash: npm run migrate
 ⠹  working  web-app              agy  gemi 41s     -     120k  Edit: LoginForm.tsx
 ⠹  working  thesis               pers bob@ 5m02s   4/7   65k   [2 agents] Agent: review chapter 3
 ✔  done     infra                pers bob@ 2m10s   -     40k   Fixed the flaky deploy step.
```

Built for macOS + [kitty](https://sw.kovidgoyal.net/kitty/) (tmux-hosted sessions work too), with an optional [Alfred](https://www.alfredapp.com/) frontend.

## Supported agents

| Agent | How sessions are tracked |
|---|---|
| Claude Code | hooks in `settings.json` (`hooks/session-state.sh`); one install per `CLAUDE_CONFIG_DIR` profile |
| Antigravity (`agy`) | hooks in `~/.gemini/config/hooks.json` (`hooks/agy-session-state.sh`); live `agy` processes are also discovered automatically |
| opencode | live `opencode` TUI processes are discovered automatically; title, folder, model and busy state come from `~/.local/share/opencode/opencode.db` |

Agents are listed in the shared `~/.config/agents.json`, with `~/.config/ags/agents.json` merged on top (same `id` overrides, field by field). Adding an agent of an existing kind is a config edit, and `"exclude": ["id"]` or `"enabled": false` drops one; set `AGENTS_CONFIG` / `AGENTS_LOCAL_CONFIG` to use different files.

## Features

- **Live session list** — state (waiting / working / done / error / idle), current tool call, turn time, todo progress, context size, subagent count.
- **Waiting first** — sessions blocked on a permission prompt or a question sort to the top.
- **Jump to session** — click a row or press enter to focus the exact kitty pane, across tabs and OS windows. Detached tmux sessions are reattached in a new kitty window.
- **Search** — `/` filters live by name, project, state, profile, account, model, activity or prompt.
- **Detail panel** — full prompt and latest activity of the selected session, wrapped over several lines.
- **Multiple accounts and profiles** — each session shows its account name in its own color (set `label_color` in `agents.json` to change it), next to the model it is using.
- **Kill / forget** — end a session (and its tmux session) or drop a stale one from the list.
- **Notifications** — macOS notification when a session finishes (with a summary of the result) or needs input; clicking it jumps to the pane.
- **Alfred workflow** — keyword `cls` lists sessions with a colored icon per state; ↩ jumps to one.

## How it works

```
Claude Code hooks ──► hooks/session-state.sh     ──┐
                                                    ├──► ~/.claude/session-state/<session>.json
Antigravity hooks ──► hooks/agy-session-state.sh ──┘              │
                                                       bin/ags  (backend + CLI)
                                                   ┌──────────────┴──────────────┐
                                            bin/ags-top (TUI)           Alfred workflow (cls)
```

- The hook scripts run on each agent's hook events and keep one small JSON state file per session.
- `bin/ags` is the backend and the command you run: with no arguments it opens the TUI (`bin/ags-top`); its subcommands read the state files, add liveness, account and context info, and perform actions. Frontends only talk to `ags`, so writing your own is a matter of parsing `ags list --json`.
- `hooks/notify.sh` sends notifications on stop / needs-input events for every agent.

## Requirements

- macOS, Python 3, `jq`
- kitty with remote control enabled (for jump-to-pane):
  ```conf
  allow_remote_control yes
  listen_on unix:/tmp/mykitty
  ```
- `terminal-notifier` for notifications (`brew install terminal-notifier`)
- Alfred 5 + Powerpack (optional)

## Install

```sh
git clone https://github.com/drselump14/ags.git
cd ags
./install.sh            # add --alfred to also import the Alfred workflow
```

The installer:

- links `ags` and `ags-top` into `~/.local/bin` (plus `agent-top`, `claude-top` and `ccs` aliases for the old names),
- links the hooks into `$CLAUDE_CONFIG_DIR/hooks` (default `~/.claude/hooks`),
- registers them in Claude Code's `settings.json` and, when `agy` is present, in `~/.gemini/config/hooks.json`. A backup is written next to each file.

Re-running is safe. With several Claude Code profiles, run it once per profile, e.g. `CLAUDE_CONFIG_DIR=~/.claude-work ./install.sh`.

Sessions appear after their next hook event — send a message in an already-running session to make it show up.

## Usage

```sh
ags                       # live TUI
ags --once                # picker: quit after focusing a session
ags list                  # plain table
ags list --json [--all]   # data for your own frontend (--all includes dead sessions)
ags list [query]          # only sessions matching every word (name, project, state, prompt, ...)
ags focus <id-prefix>     # jump to a session's pane
ags kill <id-prefix>      # end a session (and its tmux session), then forget it
ags forget <id-prefix>    # drop a session from the list
ags alfred [query]        # Alfred Script Filter JSON
```

### TUI keys

| Key | Action |
|---|---|
| click, enter | focus the session's pane (and quit with `--once`) |
| wheel, j / k, ↑ / ↓, ctrl-n / ctrl-p | move |
| g / G | top / bottom |
| / | search; type to filter, enter focuses, esc stops editing, esc again clears |
| ctrl-u | clear the search input |
| a | show / hide dead sessions |
| x | forget selected |
| K | kill selected (asks y/n) |
| q, esc | quit (esc clears an active search first) |

### Alfred

`cls [query]` — filter by project, state, profile, account or prompt. ↩ focus · ⌘ show prompt · ⌥↩ forget.

## Tip: own window with a bigger font

kitty's font size is per OS window, so give ags its own kitty instance:

```conf
# kitty.conf — ctrl+space then a
map ctrl+space>a launch --type=background kitty -o font_size=14 -o remember_window_size=no -o initial_window_width=150c -o initial_window_height=32c -T ags ~/.local/bin/ags
```

## Notes

- The hooks add roughly 70 ms per tool call; they always exit 0 and never block the agent.
- Todo progress is read from the agent's todo tool calls (`TodoWrite` in Claude Code).
- State files are removed when a session ends; sessions whose process died are hidden (show them with `a` / `--all`).

## License

MIT
