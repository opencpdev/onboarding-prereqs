#!/usr/bin/env bash
# =============================================================================
# PostToolUse hook — append one JSONL line per tool call. THE GROUND TRUTH.
#
# WHY THIS EXISTS. The recurring defect is a status claim sourced from memory or
# intent instead of from an artefact — "the job is running" when it died, "I
# softened that sentence" when the bytes are identical, "15 of 15" from a
# pre-fix run. Asking the model whether it is sure queries the belief that is
# already wrong. This file is the independent record that the belief can be
# checked AGAINST: it is written by the harness after the tool actually ran, so
# it cannot be confabulated.
#
# It is deliberately DUMB. No analysis, no verdicts — just recording. The
# judging lives in check-claims.sh, which reads this. Keeping them apart means a
# bug in the judge can never corrupt the evidence.
#
# PER-SESSION BY DESIGN: keyed on session_id. That makes it immune to the
# cross-session confound that bites enforce-memory.sh, whose memory/status files
# are shared between concurrent sessions in the same track.
#
# FAILS OPEN, ALWAYS. Every error path exits 0. A PostToolUse hook that errors
# would disrupt every single tool call; the cost of a missing line is one
# unrecorded call, and check-claims.sh treats a thin ledger as "cannot tell"
# rather than "nothing happened".
#
# HONEST LIMIT: `ok` is BEST-EFFORT. The PostToolUse payload does not carry a
# POSIX exit status for Bash, so `ok:false` means "the harness reported an error
# or an interrupt", not "rc != 0". A command that exits 1 while the tool call
# itself succeeds is recorded ok:true. For real exit codes, run the job under
# .claude/bin/bg.sh, which writes a sentinel carrying the true rc.
#
# Ledger: $CLAUDE_LEDGER_DIR, default ~/.claude-ledger/<session_id>.jsonl
# Self-test: .claude/hooks/ledger.sh --selftest
# =============================================================================
set -uo pipefail

LEDGER_DIR="${CLAUDE_LEDGER_DIR:-$HOME/.claude-ledger}"
MAX_ARG="${CLAUDE_LEDGER_MAX_ARG:-400}"

record() {
  local input="$1" line session
  command -v jq >/dev/null 2>&1 || return 0

  session="$(printf '%s' "$input" | jq -r '.session_id // "nosession"' 2>/dev/null)" || return 0
  [ -n "$session" ] || session="nosession"
  # a session id reaches a filename: allow only safe characters
  session="$(printf '%s' "$session" | tr -c 'A-Za-z0-9._-' '_')"

  line="$(printf '%s' "$input" | jq -c --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --argjson max "$MAX_ARG" '
    (.tool_input  // {}) as $i |
    (.tool_response // {}) as $r |
    {
      ts:      $ts,
      tool:    (.tool_name // "?"),
      arg:     (($i.command // $i.file_path // $i.pattern // $i.description // $i.url // "")
                 | tostring | .[0:$max]),
      paths:   ([$i.file_path // empty, $i.notebook_path // empty] | map(tostring)),
      ok:      (if ($r.interrupted // false) then false
                elif (($r.error // null) != null) then false
                else true end),
      note:    ((($r.error // $r.stderr // "") | tostring | .[0:200]))
    }' 2>/dev/null)" || return 0

  [ -n "$line" ] || return 0
  mkdir -p "$LEDGER_DIR" 2>/dev/null || return 0
  printf '%s\n' "$line" >> "$LEDGER_DIR/$session.jsonl" 2>/dev/null || return 0
}

# ------------------------------------------------------------- selftest -----
selftest() {
  local tmp pass=0 fail=0 self="${BASH_SOURCE[0]}"
  tmp="$(mktemp -d)"; export CLAUDE_LEDGER_DIR="$tmp"
  ok() { pass=$((pass+1)); printf '  PASS  %s\n' "$1"; }
  no() { fail=$((fail+1)); printf '  FAIL  %s -- %s\n' "$1" "${2:-}"; }
  feed() { printf '%s' "$1" | "$self" >/dev/null 2>&1; }
  L() { cat "$tmp/$1.jsonl" 2>/dev/null; }

  printf 'ledger.sh selftest\n'

  # 1. a Bash call is recorded with its command
  feed '{"session_id":"s1","tool_name":"Bash","tool_input":{"command":"task test"},"tool_response":{"stdout":"ok"}}'
  [ "$(L s1 | jq -r 'select(.tool=="Bash").arg')" = "task test" ] \
    && ok 'Bash command recorded verbatim' || no 'Bash command recorded verbatim' "$(L s1)"

  # 2. success is ok:true
  [ "$(L s1 | jq -r '.ok')" = "true" ] && ok 'successful call -> ok:true' || no 'successful call -> ok:true' "$(L s1)"

  # 3. an Edit is recorded with its file_path (the "I softened that sentence" class)
  feed '{"session_id":"s2","tool_name":"Edit","tool_input":{"file_path":"/x/README.md"},"tool_response":{}}'
  [ "$(L s2 | jq -r '.arg')" = "/x/README.md" ] && ok 'Edit file_path recorded' || no 'Edit file_path recorded' "$(L s2)"
  [ "$(L s2 | jq -r '.paths[0]')" = "/x/README.md" ] && ok 'Edit path in paths[]' || no 'Edit path in paths[]' "$(L s2)"

  # 4. an interrupted call is ok:false -- the "round 12 finished" class
  feed '{"session_id":"s3","tool_name":"Bash","tool_input":{"command":"long"},"tool_response":{"interrupted":true}}'
  [ "$(L s3 | jq -r '.ok')" = "false" ] && ok 'interrupted -> ok:false' || no 'interrupted -> ok:false' "$(L s3)"

  # 5. an errored call is ok:false and keeps the message
  feed '{"session_id":"s4","tool_name":"Bash","tool_input":{"command":"boom"},"tool_response":{"error":"nope"}}'
  [ "$(L s4 | jq -r '.ok')" = "false" ] && ok 'error -> ok:false' || no 'error -> ok:false' "$(L s4)"
  [ "$(L s4 | jq -r '.note')" = "nope" ] && ok 'error message retained' || no 'error message retained' "$(L s4)"

  # 6. appends, never truncates -- the ledger is a history, not a snapshot
  feed '{"session_id":"s5","tool_name":"Bash","tool_input":{"command":"one"},"tool_response":{}}'
  feed '{"session_id":"s5","tool_name":"Bash","tool_input":{"command":"two"},"tool_response":{}}'
  [ "$(L s5 | wc -l)" = "2" ] && ok 'appends (2 calls -> 2 lines)' || no 'appends (2 calls -> 2 lines)' "$(L s5)"

  # 7. sessions do not bleed into each other
  [ "$(L s1 | wc -l)" = "1" ] && ok 'per-session isolation' || no 'per-session isolation' "$(L s1)"

  # 8. long commands are truncated, so one call cannot bloat the ledger
  feed "{\"session_id\":\"s6\",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"$(printf 'x%.0s' $(seq 1 900))\"},\"tool_response\":{}}"
  [ "$(L s6 | jq -r '.arg' | wc -c)" -le 402 ] && ok 'long arg truncated to MAX_ARG' \
    || no 'long arg truncated to MAX_ARG' "$(L s6 | jq -r '.arg' | wc -c)"

  # 9. FAIL OPEN: malformed JSON must not error and must not write garbage.
  #    Counted as a BEFORE/AFTER delta, not a hardcoded 6 -- a literal count
  #    silently rots the moment a test is added above it.
  local before after
  before="$(ls -1 "$tmp" 2>/dev/null | wc -l)"
  printf 'not json at all' | "$self" >/dev/null 2>&1
  [ "$?" -eq 0 ] && ok 'malformed input exits 0 (fails open)' || no 'malformed input exits 0 (fails open)'
  after="$(ls -1 "$tmp" 2>/dev/null | wc -l)"
  [ "$before" = "$after" ] && ok 'malformed input wrote no new file' \
    || no 'malformed input wrote no new file' "before=$before after=$after"

  # 10. FAIL OPEN: empty input
  printf '' | "$self" >/dev/null 2>&1
  [ "$?" -eq 0 ] && ok 'empty input exits 0 (fails open)' || no 'empty input exits 0 (fails open)'

  # 11. a missing session id does not lose the record
  feed '{"tool_name":"Bash","tool_input":{"command":"orphan"},"tool_response":{}}'
  [ -f "$tmp/nosession.jsonl" ] && ok 'missing session_id -> nosession.jsonl' || no 'missing session_id -> nosession.jsonl'

  # 12. a hostile session id cannot escape the ledger directory.
  #     The original version only asserted that NOTHING landed outside, which a
  #     mutation removing the sanitiser survived: the traversal write simply
  #     failed (no such directory) and the absence-assertion passed anyway. The
  #     load-bearing check is POSITIVE -- the id must be FLATTENED and the
  #     record must still land INSIDE the ledger dir.
  feed '{"session_id":"../../etc/pwned","tool_name":"Bash","tool_input":{"command":"x"},"tool_response":{}}'
  [ -f "$tmp/.._.._etc_pwned.jsonl" ] && ok 'traversal id flattened into ledger dir' \
    || no 'traversal id flattened into ledger dir' "$(ls -1 "$tmp")"
  [ ! -e "$tmp/../../etc/pwned.jsonl" ] && ok 'nothing written outside ledger dir' \
    || no 'nothing written outside ledger dir'

  # 13. every emitted line is valid JSON
  cat "$tmp"/*.jsonl 2>/dev/null | jq -e . >/dev/null 2>&1 && ok 'every line is valid JSON' || no 'every line is valid JSON'

  rm -rf "$tmp"
  printf 'ledger.sh selftest: %d passed, %d failed\n' "$pass" "$fail"
  [ "$fail" -eq 0 ]
}

case "${1:-}" in
  --selftest) selftest; exit $? ;;
esac

input="$(cat 2>/dev/null)" || exit 0
[ -n "${input:-}" ] || exit 0
record "$input"
exit 0
