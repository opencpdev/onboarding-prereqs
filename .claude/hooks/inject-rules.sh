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

# committed per-item status file (overridable). Tracker.md is READ-ONLY, so its
# own Status column is never updated and is NOT a source of truth. If a track
# has this file, it is the authority. Absent => degrade silently (a track that
# hasn't adopted it still gets the plain Tracker rows below).
status_file="${CLAUDE_STATUS_FILE:-$cwd/tracker-status.md}"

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
  if [ -f "$status_file" ]; then
    echo "!! Tracker.md's own Status column is STALE BY DESIGN (read-only file; every"
    echo "!! row reads 'Backlog' regardless of real progress). DO NOT read status from"
    echo "!! it. Authoritative status: $status_file"
  fi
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
    echo "(No prior Tracker ID in memory — pick the next not-Done item in dep order,"
    echo " reading real status from the status file below, NOT from Tracker.md.)"
  fi
  echo
fi

# --- authoritative per-item status (start of every work item) ---------------
if [ -f "$status_file" ]; then
  echo "### AUTHORITATIVE ITEM STATUS: $status_file"
  echo "(Tracker.md's Status column is stale by design — this file is the truth.)"
  # overall tally
  awk -F'|' 'NF>3 && $2 ~ /^ *[A-Z]-[0-9]+ *$/ {
      s=$4; gsub(/[[:space:]]/,"",s); if(s!="") c[s]++
    } END {
      printf "Overall:"; for(k in c) printf " %s=%d", k, c[k]; print ""
    }' "$status_file" 2>/dev/null || true
  if [ -n "${epic:-}" ]; then
    echo "Epic $epic — real status per row:"
    awk -F'|' -v e="$epic" 'NF>3 {
        id=$2; gsub(/[[:space:]]/,"",id);
        if (id ~ "^" e "-[0-9]+$") {
          s=$4; gsub(/[[:space:]]/,"",s);
          t=$3; sub(/^[[:space:]]+/,"",t); sub(/[[:space:]]+$/,"",t);
          if (length(t)>62) t=substr(t,1,62) "...";
          printf "  %-6s %-8s %s\n", id, s, t
        }
      }' "$status_file" 2>/dev/null || true
    echo "  -> Next item = the first row above that is NOT Done and whose Deps are all Done."
  fi

  # --- drift check: the two files must describe the SAME set of items --------
  # Tracker.md owns the row set / Deps / Acceptance; the status file owns what
  # is actually Done. Neither alone can pick the next item, so they must agree
  # on WHICH items exist. Silent divergence is how the original status rot went
  # unnoticed — surface it loudly instead.
  if [ -n "$tracker" ] && [ -f "$tracker" ]; then
    ids_of() { grep -oE '^\| *[A-Z]-[0-9]{2} *\|' "$1" 2>/dev/null \
                 | grep -oE '[A-Z]-[0-9]{2}' | sort -u; }
    missing="$(comm -23 <(ids_of "$tracker") <(ids_of "$status_file") | tr '\n' ' ')"
    orphan="$(comm -13 <(ids_of "$tracker") <(ids_of "$status_file") | tr '\n' ' ')"
    if [ -n "${missing// /}" ] || [ -n "${orphan// /}" ]; then
      echo "!! STATUS DRIFT — the two files disagree on which items exist:"
      [ -n "${missing// /}" ] && echo "!!   in Tracker.md but MISSING a status row: $missing"
      [ -n "${orphan// /}" ]  && echo "!!   in the status file but NOT in Tracker.md: $orphan"
      echo "!! Reconcile this BEFORE picking an item — a missing row means an item"
      echo "!! with no tracked status (invisible work); an orphan means a stale row."
    else
      echo "Drift check: OK — both files describe the same item set."
    fi
  fi
  echo "AT ITEM START: read this file. AT ITEM END: flip the row to Done (and stage it —"
  echo "unlike the memory file, this one IS committed, with the item's own changes)."
  echo
fi

echo "PER-TURN OBLIGATIONS: (1) TDD — write the FAILING test FIRST; (2) run \`task lint validate test policy\`;"
echo "(3) UPDATE the session memory file for this turn; (4) when an item is FINISHED, flip its row to Done in the status file above and stage it; (5) END with a <50-word git commit message on a SINGLE line (subject + details joined by \` -- \`, no line breaks)."
echo "========================================================================================"
exit 0
