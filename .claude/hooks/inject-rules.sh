#!/usr/bin/env bash
# =============================================================================
# UserPromptSubmit hook — re-inject the durable rules EVERY turn.
#
# Runs on every prompt you send. Its stdout is added to Claude's context at the
# freshest position (highest salience), so the standing rules in CLAUDE.md can't
# decay out of a long/compacted session. It also stamps a per-session turn-start
# marker that the Stop hook (enforce-memory.sh) uses to prove the memory file
# was written THIS turn.
#
# AGNOSTIC BY DESIGN: no track/cloud/path literals. Everything is discovered
# from the working directory. Enrichment (Tracker rows + sprint exit-criteria)
# degrades gracefully — if a track doesn't match the conventional layout, the
# rules still inject; only the Tracker/sprint extras are skipped.
# =============================================================================
set -uo pipefail

input="$(cat)"
cwd="$(printf '%s' "$input" | jq -r '.cwd // empty')"
session_id="$(printf '%s' "$input" | jq -r '.session_id // "nosession"')"
[ -n "$cwd" ] || cwd="$PWD"

# turn-start marker (read back by enforce-memory.sh)
: > "${TMPDIR:-/tmp}/claude-turn-${session_id}" 2>/dev/null || true

# print a "## <name>" section of a markdown file, up to the next "## " heading
print_section() { awk -v h="$1" '$0 ~ "^## " h {f=1;print;next} /^## /{f=0} f' "$2"; }

# --- find nearest CLAUDE.md by walking up from cwd (fully agnostic) ---
dir="$cwd"; claude_md=""
while [ "$dir" != "/" ]; do
  [ -f "$dir/CLAUDE.md" ] && { claude_md="$dir/CLAUDE.md"; break; }
  dir="$(dirname "$dir")"
done

# --- derive a track token from the code folder name (no hardcoded names) ---
track_base="$(basename "$cwd")"          # e.g. terraform-based-code
track="${track_base%-based-code}"        # e.g. terraform  (unchanged if suffix absent)

# --- discover the Tracker.md via a graceful fallback chain ---
tracker=""
if [ -f "$cwd/Tracker.md" ]; then
  tracker="$cwd/Tracker.md"
elif [ -f "$cwd/../prd-and-tracker-files/$track/Tracker.md" ]; then
  tracker="$cwd/../prd-and-tracker-files/$track/Tracker.md"
elif [ -d "$cwd/../prd-and-tracker-files" ]; then
  base="$cwd/../prd-and-tracker-files"
  # prefer a path containing the track token; else use it only if exactly one exists
  match="$(find "$base" -maxdepth 2 -name Tracker.md 2>/dev/null | grep "/$track/" | head -1)"
  if [ -n "$match" ]; then
    tracker="$match"
  else
    all="$(find "$base" -maxdepth 2 -name Tracker.md 2>/dev/null)"
    [ "$(printf '%s\n' "$all" | grep -c .)" = "1" ] && tracker="$all"
  fi
fi

# memory file (overridable); default = conventional per-track file in cwd
mem="${CLAUDE_MEMORY_FILE:-$cwd/claude-chat-memory.md}"

echo "================= STANDING RULES — re-read, do not skip (auto-injected) ================="
if [ -n "$claude_md" ]; then
  echo "### $claude_md"
  print_section "Hard rules"     "$claude_md"
  print_section "Session memory" "$claude_md"
  echo
fi

if [ -n "$tracker" ] && [ -f "$tracker" ]; then
  # last Tracker ID mentioned in the memory file => current epic letter
  last_id="$(grep -oE '\b[A-Z]-[0-9]{2}\b' "$mem" 2>/dev/null | tail -1 || true)"
  epic="${last_id%%-*}"
  echo "### Active Tracker: $tracker"
  if [ -n "$epic" ]; then
    echo "Last item in memory: $last_id → Epic $epic rows (pick the next unblocked one):"
    grep -E "^\| ${epic}-[0-9]" "$tracker" 2>/dev/null || true
    # current sprint's exit-criteria: find the sprint-plan row whose Epics column contains this epic
    awk -F'|' -v e="$epic" '
      /^\| \*\*S/ {
        epics=$4; gsub(/[^A-Z]/," ",epics); n=split(epics,a," ");
        for(i=1;i<=n;i++) if(a[i]==e){
          sprint=$2; gsub(/\*|[[:space:]]/,"",sprint);
          crit=$5;   sub(/^[[:space:]]+/,"",crit); sub(/[[:space:]]+$/,"",crit);
          print "Current sprint " sprint " — EXIT CRITERIA: " crit;
        }
      }' "$tracker" 2>/dev/null || true
  else
    echo "(No prior Tracker ID in memory — open the Tracker and pick the next Backlog item in dep order.)"
  fi
  echo
fi

echo "PER-TURN OBLIGATIONS: (1) TDD — write the FAILING test FIRST; (2) run \`task lint validate test policy\`;"
echo "(3) UPDATE the session memory file for this turn; (4) END with a <50-word git commit message on a SINGLE line (subject + details joined by \` -- \`, no line breaks)."
echo "========================================================================================"
exit 0
