# Running Semafor

Quick reference for starting, stopping, and disabling the traffic-light app.

## TL;DR

After `./install.sh --launch-agent`, Semafor **starts automatically at every
login**. You don't launch anything. The dot lives in your menu bar (top-right).

| I want to… | Do this |
|------------|---------|
| Start it right now | `launchctl start com.semafor.claude` (or just log in) |
| Stop it for now | Menu-bar dot → **Quit Semafor** — or `launchctl stop com.semafor.claude` |
| Disable auto-start (turn off for good) | `launchctl unload ~/Library/LaunchAgents/com.semafor.claude.plist` |
| Re-enable auto-start | `launchctl load ~/Library/LaunchAgents/com.semafor.claude.plist` |
| Check if it's running | `launchctl list \| grep semafor` (or `pgrep -fl /.local/bin/semafor`) |

## First-time setup

From the repo root:

```bash
./install.sh --launch-agent
```

This builds the app, installs the hook, wires `~/.claude/settings.json` (backed
up first), installs the binary to `~/.local/bin/semafor`, and registers the
LaunchAgent so it runs at login and starts immediately.

Without `--launch-agent`, `./install.sh` just runs it once for the current
session (no auto-start).

## Start

```bash
# Preferred: via launchd (uses the installed LaunchAgent)
launchctl start com.semafor.claude

# Or run the binary directly (foreground for this login session only)
~/.local/bin/semafor &
```

Logging in also starts it automatically when the LaunchAgent is loaded.

## Stop

```bash
# Stop the launchd-managed instance (stays stopped until next login)
launchctl stop com.semafor.claude
```

Or click the menu-bar dot → **Quit Semafor**. Because the LaunchAgent uses
`KeepAlive false`, quitting actually quits — it won't relaunch itself until the
next login.

## Disable permanently (no auto-start)

```bash
launchctl unload ~/Library/LaunchAgents/com.semafor.claude.plist
```

This stops it now **and** prevents it from starting at future logins. The plist
file stays on disk so you can re-enable it later.

## Re-enable

```bash
launchctl load ~/Library/LaunchAgents/com.semafor.claude.plist
```

## Check status

```bash
launchctl list | grep semafor      # shows the job if loaded (PID, exit code)
pgrep -fl /.local/bin/semafor       # shows the running process, if any
```

## Fully remove

```bash
launchctl unload ~/Library/LaunchAgents/com.semafor.claude.plist 2>/dev/null
rm -f ~/Library/LaunchAgents/com.semafor.claude.plist
pkill -f /.local/bin/semafor
rm -f ~/.local/bin/semafor ~/.claude/hooks/semafor.sh
rm -rf /tmp/semafor
# Then remove the semafor.sh hook lines from ~/.claude/settings.json
# (or restore a settings.json.bak.* backup the installer made).
```

## Daily use (menu-bar dot)

- **Snooze until Claude works again** — hides the floating dot so it stops
  nagging; stays hidden through red/yellow and wakes automatically (shows green)
  the moment Claude is working again.
- **Reposition** — pick which screen corner the dot sits in.
- **Hide overlay dot** — keep only the menu-bar icon, no floating dot.
- **Edit settings…** — opens `~/.claude/semafor.json` (dot sizes, blink speed);
  changes apply within ~0.5s, no restart.
- **Clear all sessions** — wipe all tracked state.
- **Quit Semafor** — stop until next login.
