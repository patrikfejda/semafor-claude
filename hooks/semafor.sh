#!/bin/bash
# semafor.sh — Claude Code traffic-light state writer.
#
# Invoked by Claude Code hooks. Reads the hook JSON payload on stdin and
# records this session's current state to /tmp/semafor/<session_id>.json,
# where the Semafor menu-bar app picks it up.
#
# Usage (from settings.json hooks):
#   semafor.sh working      # UserPromptSubmit / PreToolUse / PostToolUse / SubagentStop
#   semafor.sh permission   # PermissionRequest
#   semafor.sh idle         # Stop
#   semafor.sh notify       # Notification  (state derived from notification_type)
#   semafor.sh remove       # SessionEnd
#
# Never blocks Claude: always exits 0, does its work in well under the timeout.

state="$1"
input="$(cat)"

# jq is required (already used by the user's other hooks). Fail open if missing.
command -v jq >/dev/null 2>&1 || exit 0

sid="$(printf '%s' "$input" | jq -r '.session_id // empty')"
[ -z "$sid" ] && exit 0

dir="/tmp/semafor"
mkdir -p "$dir" 2>/dev/null || exit 0

# Guard against path traversal via a malformed session_id.
case "$sid" in
  */*|..*) exit 0 ;;
esac
f="$dir/${sid}.json"

if [ "$state" = "remove" ]; then
  rm -f "$f"
  exit 0
fi

# For Notification events, refine the state from notification_type.
if [ "$state" = "notify" ]; then
  ntype="$(printf '%s' "$input" | jq -r '.notification_type // empty')"
  case "$ntype" in
    permission_prompt) state="permission" ;;
    idle_prompt)       state="idle" ;;
    *)                 exit 0 ;;   # auth_success, elicitation_*, etc. — ignore
  esac
fi

cwd="$(printf '%s' "$input" | jq -r '.cwd // empty')"

# Parent pid is the Claude process that spawned this hook — used by the app to
# reap sessions whose process has died. Best-effort; 0 means "unknown".
ppid="$(ps -o ppid= -p "$$" 2>/dev/null | tr -d ' ')"
[ -z "$ppid" ] && ppid=0

ts="$(date +%s)"

# Build JSON with jq so spaces/quotes/backslashes in cwd are escaped correctly.
tmp="$(mktemp "${dir}/.${sid}.XXXXXX" 2>/dev/null)" || exit 0
jq -n \
  --arg sid "$sid" \
  --arg state "$state" \
  --arg cwd "$cwd" \
  --argjson pid "$ppid" \
  --argjson ts "$ts" \
  '{session_id:$sid, state:$state, cwd:$cwd, pid:$pid, ts:$ts}' \
  > "$tmp" 2>/dev/null && mv -f "$tmp" "$f" 2>/dev/null
rm -f "$tmp" 2>/dev/null

exit 0
