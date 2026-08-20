#!/usr/bin/env bash
# =============================================================================
# Stop hook — refuse to end the turn until the session memory file was updated.
#
# Fires when Claude tries to END its turn. If claude-chat-memory.md was NOT
# written this turn, it returns decision=block, which forces Claude to keep
# going and write it. Deterministic end of the "you forgot the memory file
# again" loop.
#
# AGNOSTIC BY DESIGN: no track/cloud/path literals. The memory file is resolved
# from the working directory (overridable via CLAUDE_MEMORY_FILE).
# =============================================================================
set -uo pipefail

input="$(cat)"
cwd="$(printf '%s' "$input" | jq -r '.cwd // empty')"
session_id="$(printf '%s' "$input" | jq -r '.session_id // "nosession"')"
stop_active="$(printf '%s' "$input" | jq -r '.stop_hook_active // false')"
[ -n "$cwd" ] || cwd="$PWD"

# safety valve: if we already blocked once this turn, don't loop forever
[ "$stop_active" = "true" ] && exit 0

mem="${CLAUDE_MEMORY_FILE:-$cwd/claude-chat-memory.md}"
marker="${TMPDIR:-/tmp}/claude-turn-${session_id}"

block() { jq -n --arg r "$1" '{decision:"block", reason:$r}'; exit 0; }

[ -f "$mem" ] || block "STOP: session memory file '$mem' is missing. Create it and append a full entry for this turn (the prompt + what you found/decided/created/ran + the next item), then finish."

# memory newer than the turn-start marker => it was updated this turn => allow
if [ -f "$marker" ] && [ "$mem" -nt "$marker" ]; then
  exit 0
fi

block "STOP: you did not update the session memory file this turn. Append a new dated entry (the prompt + the full substance of what you found/decided/created/ran + the next item) to '$mem' now, and confirm your reply ended with a <50-word commit message. Then finish."
