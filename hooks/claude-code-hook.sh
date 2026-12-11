#!/usr/bin/env bash
# Drop-in Claude Code hook for boring.notch Agents tab (127.0.0.1:47821).
# Tracks ONLY top-level main sessions (subagents are ignored) and deduplicates
# with Herdr via HC_TERMINAL_ID when running inside a Herdr terminal.
set -euo pipefail

PORT="${BORING_NOTCH_AGENTS_PORT:-47821}"
FOCUS_PORT="${BORING_NOTCH_HERDR_FOCUS_PORT:-47822}"
ACTION="${1:-working}"
INPUT="$(cat || true)"

# Skip if invoked from a Claude Code subagent / teammate env
if [ -n "${CLAUDE_CODE_SUBAGENT:-}" ] || [ -n "${CLAUDE_AGENT_ID:-}" ]; then
  exit 0
fi

# Parse JSON payload and skip any subagent / teammate hook invocations
PARSED="$(printf '%s' "$INPUT" | python3 -c '
import json, sys
try:
    d = json.load(sys.stdin)
except Exception:
    d = {}
event = str(d.get("hook_event_name") or "")
transcript = str(d.get("transcript_path") or "")
notif_type = str(d.get("notification_type") or "").lower()
if (
    d.get("agent_id")
    or d.get("agent_type")
    or d.get("subagent_type")
    or d.get("parent_session_id")
    or d.get("teammate_name")
    or d.get("team_name")
    or "subagent" in event.lower()
    or "/subagents/" in transcript
    or notif_type == "idle_prompt"
):
    print("SUBAGENT")
    sys.exit(0)
sid = d.get("session_id") or ""
cwd = d.get("cwd") or ""
tool = d.get("tool_name") or d.get("message") or ""
print("\t".join([sid, cwd, tool]))
' 2>/dev/null || true)"

if [ "$PARSED" = "SUBAGENT" ]; then
  exit 0
fi

IFS=$'	' read -r SESSION_ID CWD TOOL <<< "$PARSED"
[ -z "${CWD:-}" ] && CWD="$(pwd)"

# Share canonical hc-<id> key when running inside Herdr so we never create duplicates.
if [ -n "${HC_TERMINAL_ID:-}" ]; then
  AGENT_ID="hc-${HC_TERMINAL_ID}"
else
  AGENT_ID="claude-${SESSION_ID:-$(basename "$CWD")}"
fi

if [ "$ACTION" = "remove" ]; then
  curl -sf -X DELETE "http://127.0.0.1:${PORT}/agents/${AGENT_ID}" >/dev/null 2>&1 || true
  exit 0
fi

if [ -n "${HC_TERMINAL_ID:-}" ]; then
  # Inside Herdr, let herdr-sync.py own Stop->unread transitions (it knows about active subagent records & herdr.seen)
  if [ "$ACTION" = "unread" ]; then
    exit 0
  fi
  PAYLOAD="$(python3 -c 'import json,sys; print(json.dumps({"status":sys.argv[1],"summary":sys.argv[2] or None}))' "$ACTION" "${TOOL:-}")"
else
  NAME="$(basename "$CWD")"
  FOCUS_URL=""
  SOURCE="claude"
  if [ -n "${ITERM_SESSION_ID:-}" ]; then
    FOCUS_URL="http://127.0.0.1:${FOCUS_PORT}/focus-iterm/${ITERM_SESSION_ID}"
    SOURCE="iterm:claude"
  elif [ -n "${TERM_PROGRAM:-}" ]; then
    case "${TERM_PROGRAM}" in
      iTerm.app) FOCUS_URL="http://127.0.0.1:${FOCUS_PORT}/focus-app/iTerm"; SOURCE="iterm:claude" ;;
      ghostty) FOCUS_URL="http://127.0.0.1:${FOCUS_PORT}/focus-app/Ghostty"; SOURCE="ghostty:claude" ;;
      Apple_Terminal) FOCUS_URL="http://127.0.0.1:${FOCUS_PORT}/focus-app/Terminal"; SOURCE="terminal:claude" ;;
      WarpTerminal) FOCUS_URL="http://127.0.0.1:${FOCUS_PORT}/focus-app/Warp"; SOURCE="warp:claude" ;;
      vscode) SOURCE="vscode:claude" ;;
    esac
  fi
  PAYLOAD="$(python3 -c 'import json,sys; d={"name":sys.argv[1],"status":sys.argv[2],"summary":sys.argv[3],"cwd":sys.argv[4],"source":sys.argv[5]}; (d.__setitem__("focus_url", sys.argv[6]) if sys.argv[6] else None); print(json.dumps(d))' "$NAME" "$ACTION" "${TOOL:-}" "$CWD" "$SOURCE" "$FOCUS_URL")"
fi

curl -sf -X POST "http://127.0.0.1:${PORT}/agents/${AGENT_ID}"   -H 'Content-Type: application/json'   -d "$PAYLOAD" >/dev/null 2>&1 || true
