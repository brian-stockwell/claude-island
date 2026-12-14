#!/bin/sh
# CPU of a Claude Island instance that shows only finished / idle sessions (nothing animating).
# Runs a separate instance with a scratch support dir and an empty Claude home, so real sessions
# (which may be working, i.e. animating) don't count. Usage: scripts/idle-cpu.sh [seconds]
set -u
cd "$(dirname "$0")/.."
SECS="${1:-20}"
T=$(mktemp -d "${TMPDIR:-/tmp}/island-cpu.XXXXXX")
mkdir -p "$T/support" "$T/claude"
open -n -g --env "CLAUDE_ISLAND_NO_FOCUS_PROMPT=1" --env "CLAUDE_ISLAND_SUPPORT=$T/support" --env "CLAUDE_ISLAND_CLAUDE_HOME=$T/claude" "build/Claude Island.app"
i=0; while [ ! -s "$T/support/app.pid" ] && [ $i -lt 100 ]; do sleep 0.1; i=$((i+1)); done
PID=$(cat "$T/support/app.pid")
# Two sessions: one done, one idle (SessionStart only). Their pids are this shell's, alive for the test.
for ev in '{"session_id":"cpu-a","hook_event_name":"UserPromptSubmit","cwd":"/tmp/a","prompt":"x"}' \
          '{"session_id":"cpu-a","hook_event_name":"Stop","cwd":"/tmp/a"}' \
          '{"session_id":"cpu-b","hook_event_name":"SessionStart","cwd":"/tmp/b","source":"startup"}'; do
  printf '%s' "$ev" | CLAUDE_ISLAND_SUPPORT="$T/support" hooks/island-hook
done
sleep 5   # let the done bulge (3.2 s) finish and the island settle collapsed
echo "pid $PID, sampling %cpu every second for ${SECS}s:"
n=0; sum=0
while [ $n -lt "$SECS" ]; do
  c=$(ps -p "$PID" -o %cpu= | tr -d ' ')
  printf '%s ' "$c"
  sum=$(echo "$sum + $c" | bc); n=$((n+1)); sleep 1
done
echo; echo "mean %cpu: $(echo "scale=2; $sum / $n" | bc)"
echo "cumulative cpu time: $(ps -p "$PID" -o time= | tr -d ' ')"
kill "$PID"; rm -rf "$T"
