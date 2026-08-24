#!/bin/bash
# Semafor installer: build the app, install the hook, wire settings.json,
# and (optionally) set up launch-at-login. Safe to re-run.
set -euo pipefail

REPO="$(cd "$(dirname "$0")" && pwd)"
HOOKS_DIR="$HOME/.claude/hooks"
BIN_DEST="$HOME/.local/bin/semafor"
PLIST="$HOME/Library/LaunchAgents/com.semafor.claude.plist"

echo "==> Building Semafor (release)…"
( cd "$REPO" && swift build -c release )
BIN_SRC="$REPO/.build/release/Semafor"

echo "==> Installing hook -> $HOOKS_DIR/semafor.sh"
mkdir -p "$HOOKS_DIR"
cp "$REPO/hooks/semafor.sh" "$HOOKS_DIR/semafor.sh"
chmod +x "$HOOKS_DIR/semafor.sh"

echo "==> Installing binary -> $BIN_DEST"
mkdir -p "$(dirname "$BIN_DEST")"
cp "$BIN_SRC" "$BIN_DEST"

echo "==> Wiring hooks into ~/.claude/settings.json"
python3 "$REPO/scripts/merge_settings.py"

if [ "${1:-}" = "--launch-agent" ]; then
  echo "==> Installing LaunchAgent (auto-start at login)"
  mkdir -p "$(dirname "$PLIST")"
  cat > "$PLIST" <<PLISTEOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>com.semafor.claude</string>
  <key>ProgramArguments</key><array><string>$BIN_DEST</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><false/>
</dict>
</plist>
PLISTEOF
  launchctl unload "$PLIST" 2>/dev/null || true
  pkill -f "$BIN_DEST" 2>/dev/null || true
  launchctl load "$PLIST"
  echo "    Loaded. Semafor starts automatically at every login (and now)."
else
  echo "==> Starting Semafor…"
  pkill -f "$BIN_DEST" 2>/dev/null || true
  nohup "$BIN_DEST" >/dev/null 2>&1 &
  echo "    Running. (Re-run with --launch-agent to auto-start at login.)"
fi

echo "==> Done. Look for the traffic-light dot in your menu bar."
echo "    New Claude Code sessions will report state automatically;"
echo "    already-open sessions pick it up on their next prompt."
