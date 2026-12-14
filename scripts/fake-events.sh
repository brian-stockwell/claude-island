#!/bin/sh
# Simulates three Claude Code sessions by feeding hook payloads through hooks/island-hook,
# exactly as Claude Code would. Use it to demo the island without real sessions.
#
#   scripts/fake-events.sh            # 3 sessions held 90s, then they exit (ghosts expire)
#   HOLD=20 scripts/fake-events.sh    # hold for 20s
#   scripts/fake-events.sh --end      # send SessionEnd for all three when done holding
#   scripts/fake-events.sh --keep     # leave the demo app running afterwards
#   scripts/fake-events.sh --real     # send to the real app / real support dir instead
#
# By default everything happens in a scratch support dir ($TMPDIR/claude-island-demo) with its own
# app instance, so demo runs never touch your real estimate history or log.
# Each session runs in its own background subshell, so each gets its own (live) PID - the hook
# reports $PPID, and the app drops a session once that PID is gone.
set -u
cd "$(dirname "$0")/.."
HOOK="$(pwd)/hooks/island-hook"
HOLD="${HOLD:-90}"
END=0; KEEP=0; REAL=0
for a in "$@"; do
  case "$a" in --end) END=1 ;; --keep) KEEP=1 ;; --real) REAL=1 ;; esac
done
P="$HOME/Projects"
LAUNCHED=""
if [ "$REAL" = 0 ]; then
  export CLAUDE_ISLAND_SUPPORT="${CLAUDE_ISLAND_SUPPORT:-${TMPDIR:-/tmp}/claude-island-demo}"
  mkdir -p "$CLAUDE_ISLAND_SUPPORT"
  pid=$(cat "$CLAUDE_ISLAND_SUPPORT/app.pid" 2>/dev/null)
  if [ -z "$pid" ] || ! kill -0 "$pid" 2>/dev/null; then
    [ -x "build/Claude Island.app/Contents/MacOS/ClaudeIsland" ] || { echo "build the app first: scripts/build-app.sh" >&2; exit 1; }
    rm -f "$CLAUDE_ISLAND_SUPPORT/app.pid"
    # Through LaunchServices (so macOS treats it as its own app), with the scratch support dir.
    open -n -g --env "CLAUDE_ISLAND_NO_FOCUS_PROMPT=1" --env "CLAUDE_ISLAND_SUPPORT=$CLAUDE_ISLAND_SUPPORT" "$(pwd)/build/Claude Island.app"
    i=0; while [ ! -s "$CLAUDE_ISLAND_SUPPORT/app.pid" ] && [ $i -lt 100 ]; do sleep 0.1; i=$((i+1)); done
    LAUNCHED=$(cat "$CLAUDE_ISLAND_SUPPORT/app.pid" 2>/dev/null)
    echo "demo app started (pid $LAUNCHED, support dir $CLAUDE_ISLAND_SUPPORT)"
  fi
fi

send() { printf '%s' "$1" | "$HOOK"; }
base() { printf '"session_id":"%s","cwd":"%s","transcript_path":"/dev/null","hook_event_name":"%s"' "$1" "$2" "$3"; }

session_working() (
  S=demo-working-1; C="$P/web-app"
  send "{$(base $S $C SessionStart),\"source\":\"startup\"}"
  send "{$(base $S $C UserPromptSubmit),\"prompt\":\"Add a dark mode toggle to the settings page\"}"
  # three earlier runs of the same build give the estimate some history (~2m each)
  for i in 1 2 3; do
    send "{$(base $S $C PreToolUse),\"tool_name\":\"Bash\",\"tool_use_id\":\"h$i\",\"tool_input\":{\"command\":\"demo-build --release\"}}"
    send "{$(base $S $C PostToolUse),\"tool_name\":\"Bash\",\"tool_use_id\":\"h$i\",\"duration_ms\":$((110000 + i * 5000)),\"tool_input\":{\"command\":\"demo-build --release\"},\"tool_response\":{}}"
  done
  TODOS='{"todos":[{"content":"Read the settings page","status":"completed"},{"content":"Add theme state","status":"completed"},{"content":"Build the toggle","status":"in_progress"},{"content":"Run the tests","status":"pending"},{"content":"Polish","status":"pending"},{"content":"Write notes","status":"pending"}]}'
  send "{$(base $S $C PreToolUse),\"tool_name\":\"TodoWrite\",\"tool_use_id\":\"t1\",\"tool_input\":$TODOS}"
  send "{$(base $S $C PostToolUse),\"tool_name\":\"TodoWrite\",\"tool_use_id\":\"t1\",\"tool_input\":$TODOS,\"tool_response\":{}}"
  send "{$(base $S $C PreToolUse),\"tool_name\":\"Bash\",\"tool_use_id\":\"b1\",\"tool_input\":{\"command\":\"demo-build --release\"}}"
  sleep "$HOLD"
  [ "$END" = 1 ] && send "{$(base $S $C SessionEnd),\"reason\":\"other\"}"
  true
)

session_done() (
  S=demo-done-3; C="$P/docs-site"
  sleep 1
  send "{$(base $S $C SessionStart),\"source\":\"startup\"}"
  send "{$(base $S $C UserPromptSubmit),\"prompt\":\"Fix the broken links in the README\"}"
  send "{$(base $S $C PreToolUse),\"tool_name\":\"Edit\",\"tool_use_id\":\"e1\",\"tool_input\":{\"file_path\":\"$C/README.md\"}}"
  send "{$(base $S $C PostToolUse),\"tool_name\":\"Edit\",\"tool_use_id\":\"e1\",\"tool_input\":{\"file_path\":\"$C/README.md\"},\"tool_response\":{}}"
  sleep 1
  send "{$(base $S $C Stop),\"stop_hook_active\":false}"
  sleep "$HOLD"
  [ "$END" = 1 ] && send "{$(base $S $C SessionEnd),\"reason\":\"other\"}"
  true
)

session_needs_you() (
  S=demo-needs-2; C="$P/api-server"
  sleep 1
  send "{$(base $S $C SessionStart),\"source\":\"startup\"}"
  send "{$(base $S $C UserPromptSubmit),\"prompt\":\"Migrate the users table to the new schema\"}"
  send "{$(base $S $C PreToolUse),\"tool_name\":\"Bash\",\"tool_use_id\":\"m1\",\"tool_input\":{\"command\":\"psql -f migrate.sql\"}}"
  sleep 4
  send "{$(base $S $C PermissionRequest),\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"psql -f migrate.sql\"}}"
  send "{$(base $S $C Notification),\"message\":\"Claude needs your permission to use Bash\",\"notification_type\":\"permission_prompt\"}"
  sleep "$HOLD"
  [ "$END" = 1 ] && send "{$(base $S $C SessionEnd),\"reason\":\"other\"}"
  true
)

session_working & session_done & session_needs_you &
sleep 0.2
echo "fake sessions running for ${HOLD}s (pids: $(jobs -p | tr '\n' ' '))"
wait
echo "fake sessions finished"
if [ -n "$LAUNCHED" ] && [ "$KEEP" = 0 ]; then
  sleep 2; kill "$LAUNCHED" 2>/dev/null; echo "demo app stopped"
fi
