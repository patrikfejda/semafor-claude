#!/usr/bin/env python3
"""Idempotently add Semafor hooks to ~/.claude/settings.json.

Preserves all existing config (including the user's turn_start/turn_end
Telegram hooks). Backs up settings.json before writing. Safe to re-run.
"""
import json
import os
import shutil
import sys
import time

HOOK = os.path.expanduser("~/.claude/hooks/semafor.sh")
SETTINGS = os.path.expanduser("~/.claude/settings.json")

# event -> hook group to append. matcher omitted where not applicable.
GROUPS = {
    "UserPromptSubmit": {"cmd": "working"},
    "PreToolUse":       {"cmd": "working", "matcher": "*"},
    "PostToolUse":      {"cmd": "working", "matcher": "*"},
    "SubagentStop":     {"cmd": "working"},
    "PermissionRequest": {"cmd": "permission", "matcher": "*"},
    "Notification":     {"cmd": "notify"},
    "Stop":             {"cmd": "idle"},
    "SessionEnd":       {"cmd": "remove"},
}


def group(spec):
    entry = {"type": "command", "command": f"{HOOK} {spec['cmd']}", "timeout": 5}
    g = {"hooks": [entry]}
    if "matcher" in spec:
        g["matcher"] = spec["matcher"]
    return g


def already_present(event_groups):
    """True if any group in this event already calls semafor.sh."""
    for g in event_groups:
        for h in g.get("hooks", []):
            if "semafor.sh" in h.get("command", ""):
                return True
    return False


def main():
    if not os.path.exists(SETTINGS):
        settings = {}
    else:
        with open(SETTINGS) as f:
            settings = json.load(f)
        backup = f"{SETTINGS}.bak.{int(time.time())}"
        shutil.copy2(SETTINGS, backup)
        print(f"Backed up settings.json -> {backup}")

    hooks = settings.setdefault("hooks", {})
    added, skipped = [], []
    for event, spec in GROUPS.items():
        event_groups = hooks.setdefault(event, [])
        if already_present(event_groups):
            skipped.append(event)
            continue
        event_groups.append(group(spec))
        added.append(event)

    with open(SETTINGS, "w") as f:
        json.dump(settings, f, indent=2)
        f.write("\n")

    print(f"Added Semafor hooks for: {', '.join(added) if added else '(none)'}")
    if skipped:
        print(f"Already present, skipped: {', '.join(skipped)}")


if __name__ == "__main__":
    try:
        main()
    except Exception as e:  # noqa: BLE001 — surface any failure, don't half-write
        print(f"ERROR: {e}", file=sys.stderr)
        sys.exit(1)
