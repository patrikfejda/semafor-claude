# semafor-claude

A macOS traffic-light overlay for Claude Code. When you have several Claude
sessions running and you've wandered off to do something else, a small
always-on-top dot (and a menu-bar icon) tells you at a glance whether the agents
need you:

| Light | Meaning |
|-------|---------|
| 🟢 green  | at least one session working, none needs you — leave them be |
| 🟡 yellow | a session is **blocked on your approval** (pulsing) |
| 🔴 red    | a session **finished and is waiting** for your next prompt (pulsing) |
| (hidden)  | no live sessions |

The floating dot sits in a screen corner **above everything, including
fullscreen video**, and is click-through so it never gets in your way.

## Install

Requires **macOS 13+** and the Xcode command-line tools (`xcode-select --install`).

```bash
git clone https://github.com/patrikfejda/semafor-claude.git
cd semafor-claude
./install.sh                 # builds, installs the hook, wires ~/.claude/settings.json, starts it
```

That one script builds the app, drops the hook into `~/.claude/hooks/`, merges the
hook config into your `~/.claude/settings.json` (non-destructively), and launches
Semafor. Open any Claude Code session and the dot appears. To also start it
automatically at every login:

```bash
./install.sh --launch-agent
```

To remove it: quit from the menu bar, delete `~/.local/bin/semafor` and
`~/.claude/hooks/semafor.sh`, and remove the `semafor` entries from
`~/.claude/settings.json` (plus `~/Library/LaunchAgents/com.semafor.claude.plist`
if you used `--launch-agent`).

## How it works

```
Claude Code session ──hook──▶ hooks/semafor.sh ──writes──▶ /tmp/semafor/<session_id>.json
                                                                     │
                                            Semafor.app polls (0.5s) ┘──▶ menu-bar + floating dot
```

- **Hooks** (`hooks/semafor.sh`) fire on Claude Code events and write one small
  JSON file per session recording its state and the owning process's pid.
- **The app** (`Sources/Semafor/main.swift`, AppKit, no Dock icon) reads those
  files, computes the aggregate light, and draws it.

### State mapping

| Claude Code hook | Session state | Light |
|------------------|---------------|-------|
| `UserPromptSubmit`, `PreToolUse`, `PostToolUse`, `SubagentStop` | working | 🟢 |
| `PermissionRequest`, `Notification`(`permission_prompt`) | permission | 🟡 |
| `Stop`, `Notification`(`idle_prompt`) | idle | 🔴 |
| `SessionEnd` | (file removed) | — |

### Aggregate & priority

One light for all sessions, most-urgent-wins: **red > yellow > green**
(a finished, idle agent outranks an approval block). Per-session detail is in
the menu-bar dropdown.

### Reaping dead sessions

Each state file records the Claude process pid. The app removes a **green**
file whose process has died (a crashed working session). **Red/yellow** files
are kept even if the process looks gone, so a "needs you" signal is never
silently lost — clear those with *Clear all sessions* in the menu, or they
vanish on the next `SessionEnd`.

## Install

```bash
./install.sh                 # build, install hook, wire settings.json, run now
./install.sh --launch-agent  # also auto-start at login (LaunchAgent)
```

The installer **backs up** `~/.claude/settings.json` before editing and only
**appends** Semafor hooks — existing hooks are preserved. Re-running is safe
(idempotent). Already-open sessions start reporting on their next prompt.

### Turning it on / off

See **[RUNNING.md](RUNNING.md)** for the full start/stop/disable reference.

With `--launch-agent` it **starts automatically at every login** — you don't
launch anything. To control it:

```bash
# start now
launchctl start com.semafor.claude        # or just log in

# stop until next login
launchctl stop com.semafor.claude          # (menu → Quit Semafor also works)

# stop permanently (disable auto-start)
launchctl unload ~/Library/LaunchAgents/com.semafor.claude.plist

# re-enable auto-start
launchctl load ~/Library/LaunchAgents/com.semafor.claude.plist
```

## Configuration

Live-tunable via `~/.claude/semafor.json` — edited from the menu (*Edit settings…*)
or any editor. The app hot-reloads it within 0.5s; no rebuild or restart needed.
Malformed JSON is ignored (defaults kept), so you can't break the app by editing.

| Key | Default | Meaning |
|-----|---------|---------|
| `baseDotSize` | `26` | Base dot diameter in points. |
| `greenScale` | `1.0` | Size multiplier when green (working). |
| `yellowScale` | `1.15` | Size multiplier when yellow (needs approval). |
| `redScale` | `1.6` | Size multiplier when red — the "waiting for you" dot is bigger. |
| `pulseSeconds` | `0.9` | Blink half-cycle for yellow (full blink ≈ 2×). |
| `redPulseSeconds` | `1.6` | Blink half-cycle for red — longer = slower, more deliberate blink. |

The floating window is always sized for the largest possible dot and the circle
is drawn centered, so changing scales never shifts the dot's position.

## Menu-bar controls

- **Snooze until Claude works again** (shown only while something needs you) →
  hides the overlay dot so it stops nagging while you do something else. It stays
  hidden through any red/yellow, and **wakes automatically the moment Claude is
  working again** (aggregate green) — the green light comes on and normal
  operation resumes from there. *Wake up now* un-snoozes immediately. (The
  menu-bar dot still shows the true color while snoozed; only the floating dot
  is hidden.)
- **Reposition** → Top/Bottom × Left/Right corner (remembered).
- **Hide overlay dot** → keep only the menu-bar icon.
- **Clear all sessions** → wipe all tracked state.
- **Quit Semafor**.

## Uninstall

```bash
launchctl unload ~/Library/LaunchAgents/com.semafor.claude.plist 2>/dev/null
rm -f ~/Library/LaunchAgents/com.semafor.claude.plist
pkill -f "/.local/bin/semafor"; rm -f ~/.local/bin/semafor
rm -f ~/.claude/hooks/semafor.sh
# restore settings from the timestamped backup the installer made, or remove the
# semafor.sh hook entries from ~/.claude/settings.json by hand.
rm -rf /tmp/semafor
```

## Files

```
hooks/semafor.sh            state writer invoked by Claude Code hooks
Sources/Semafor/main.swift  the menu-bar + overlay app (AppKit)
Package.swift               SwiftPM manifest
scripts/merge_settings.py   idempotent, backup-first settings.json merger
install.sh                  build + install + wire + launch
```

## Requirements

macOS 13+, Swift/Xcode toolchain, `jq` (used by the hook, as your other hooks do).
