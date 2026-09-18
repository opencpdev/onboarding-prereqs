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
status_file="${CLAUDE_STATUS_FILE:-$cwd/tracker-status.md}"
marker="${TMPDIR:-/tmp}/claude-turn-${session_id}"

block() { jq -n --arg r "$1" '{decision:"block", reason:$r}'; exit 0; }

[ -f "$mem" ] || block "STOP: session memory file '$mem' is missing. Create it and append a full entry for this turn (the prompt + what you found/decided/created/ran + the next item), then finish."

# --- gate 1: memory updated this turn? -------------------------------------
if ! { [ -f "$marker" ] && [ "$mem" -nt "$marker" ]; }; then
  block "STOP: you did not update the session memory file this turn. Append a new dated entry (the prompt + the full substance of what you found/decided/created/ran + the next item) to '$mem' now, and confirm your reply ended with a <50-word commit message. Then finish."
fi

# --- gate 2: item declared Done => the committed status file must be updated -
# Only fires when THIS turn's memory entry actually declares an item Done, so
# ordinary non-item turns are never blocked. Degrades silently on a track that
# has no status file.
if [ -f "$status_file" ]; then
  # THIS TURN'S ENTRY = from the last ENTRY heading to EOF, where an entry
  # heading is EITHER of the two conventions this file has used: the original
  # "### Turn N" and the later "## <ISO date> — ...". Matching only the first
  # was a false-positive generator and it fired the day hooks went live:
  # measured, the last "### Turn" heading sat at line 1640 of 10402, so
  # "this turn's entry" was 8762 lines covering ~40 past entries, yielding 15
  # historical `Marked <ID> Done` lines. The hook then demanded M-05 be
  # flipped to Done — a row already Done with two commits recorded. Matching
  # both conventions makes the window the 84 lines it should be.
  #
  # A NARROWER WINDOW IS THE SAFE DIRECTION for this gate: too wide blocks on
  # work finished days ago (and teaches everyone to ignore the hook), while too
  # narrow only misses an enforcement. Same fail-open asymmetry as the rest of
  # this repo's hooks.
  last_entry="$(awk '/^### Turn/ || /^## 20[0-9][0-9]-/{buf=""} {buf=buf $0 "\n"} END{printf "%s", buf}' "$mem" 2>/dev/null || true)"
  done_id=""
  for cand in $(printf '%s' "$last_entry" \
      | grep -oiE 'marked +\**([A-Z]-[0-9]{2})\** +\**done\**' \
      | grep -oE '[A-Z]-[0-9]{2}' | sort -u); do
    # only enforce for IDs that are actually rows in the status file — keeps
    # separate backlogs (e.g. R-NN remediation items) from false-positiving
    if grep -qE "^\| *${cand} *\|" "$status_file" 2>/dev/null; then
      done_id="$cand"; break
    fi
  done
  if [ -n "$done_id" ] && ! [ "$status_file" -nt "$marker" ]; then
    block "STOP: this turn's memory entry declares $done_id Done, but you did not update '$status_file'. Tracker.md is read-only and its Status column is stale by design, so that file is the ONLY durable status record. Flip $done_id's row to Done there now (with its commit SHA once known), stage it alongside the item's own changes, then finish."
  fi
fi

exit 0
