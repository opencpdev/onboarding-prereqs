#!/usr/bin/env bash
# =============================================================================
# UserPromptSubmit hook — put the REAL background state in front of the model
#                         BEFORE it answers, every turn, unasked.
#
# WHY UNASKED. The original proposal only injected this when the operator's
# prompt matched "still running|is it done". That closes the window only at the
# moment they think to ask — and the ten-hour failure happened precisely because
# nobody asked for ten hours. So the job table prints on EVERY turn. A claim
# that contradicts it is then visible to the operator in the same message, which
# is the property that matters: a wrong answer becomes falsifiable on sight.
#
# WHAT IT PRINTS (sections are omitted entirely when empty, so a quiet turn
# costs nothing):
#   1. background jobs and their THREE-state status, straight from bg.sh
#   2. claim warnings check-claims.sh recorded last turn -- this is what makes
#      warn mode non-silent, and is why L3 was built before L2
#   3. the recent tool ledger, but only when the prompt is actually ASKING
#      about status, since that section is the bulky one
#
# FAILS OPEN and stays small: hard line cap, every path exits 0.
# Self-test: .claude/hooks/inject-state.sh --selftest
# =============================================================================
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)" || exit 0
BG="${CLAUDE_BG_BIN:-$here/../bin/bg.sh}"
LEDGER_DIR="${CLAUDE_LEDGER_DIR:-$HOME/.claude-ledger}"
CLAIMS_DIR="${CLAUDE_CLAIMS_DIR:-$HOME/.claude-claims}"
MAX_LINES="${CLAUDE_STATE_MAX_LINES:-45}"
ASK_RE='still running|is it (done|finished)|did (you|it) (finish|run|work|complete)|what happened|any (luck|progress)|progress|status|finished yet|done yet'

emit() {
  local input="$1" session prompt out="" jobs warn led
  session="$(printf '%s' "$input" | jq -r '.session_id // "nosession"' 2>/dev/null)"
  session="$(printf '%s' "${session:-nosession}" | tr -c 'A-Za-z0-9._-' '_')"
  prompt="$(printf '%s' "$input" | jq -r '.prompt // ""' 2>/dev/null)"

  # --- 1. background jobs (always, when any exist) -------------------------
  if [ -x "$BG" ]; then
    jobs="$("$BG" --status 2>/dev/null | grep -v '^no background jobs' || true)"
    [ -n "$jobs" ] && out="${out}BACKGROUND JOBS (from bg.sh sentinels -- CANNOT-TELL means exactly that):
${jobs}
"
  fi

  # --- 2. claim warnings from last turn (always, shown once) ---------------
  if [ -s "$CLAIMS_DIR/$session.warn" ]; then
    warn="$(cat "$CLAIMS_DIR/$session.warn" 2>/dev/null)"
    out="${out}UNSUPPORTED CLAIMS DETECTED IN YOUR LAST REPLY (check-claims.sh):
${warn}
"
    mv -f "$CLAIMS_DIR/$session.warn" "$CLAIMS_DIR/$session.warn.shown" 2>/dev/null || true
  fi

  # --- 3. ledger tail (only when the prompt is asking about status) --------
  if printf '%s' "$prompt" | grep -qiE "$ASK_RE" 2>/dev/null; then
    if [ -s "$LEDGER_DIR/$session.jsonl" ]; then
      led="$(tail -n 12 "$LEDGER_DIR/$session.jsonl" 2>/dev/null \
             | jq -r '"  \(.ts)  \(.tool)  ok=\(.ok)  \(.arg[0:90])"' 2>/dev/null || true)"
      [ -n "$led" ] && out="${out}RECENT TOOL CALLS THIS SESSION (the ledger -- this is what actually ran):
${led}
"
    else
      out="${out}RECENT TOOL CALLS: ledger is EMPTY for this session -- nothing has run.
"
    fi
  fi

  [ -n "$out" ] || return 0
  printf '=============== LIVE STATE (inject-state.sh) ===============\n'
  printf '%s' "$out" | head -n "$MAX_LINES"
  printf '============ END LIVE STATE -- prefer these facts to memory ============\n'
}

# ------------------------------------------------------------- selftest -----
# ASSERTIONS ARE DELIBERATELY PIPELINE-FREE. An earlier version of this
# selftest used `run ... | grep -q PATTERN`, and every presence-assertion
# failed while every absence-assertion passed. Cause (R-34, already documented
# in this repo's CLAUDE.md and walked into again here): `grep -q` exits on its
# FIRST match and closes the pipe, the writer takes SIGPIPE, and under
# `set -o pipefail` the pipeline yields 141 WITH THE PATTERN PRESENT -- which
# the `&&`/`||` idiom scores as a failed assertion. So output is captured into
# a variable and matched with `case`, which forks nothing and cannot SIGPIPE.
selftest() {
  local tmp pass=0 fail=0 self o
  self="${BASH_SOURCE[0]}"
  tmp="$(mktemp -d)"
  export CLAUDE_LEDGER_DIR="$tmp/led" CLAUDE_CLAIMS_DIR="$tmp/clm" CLAUDE_BG_DIR="$tmp/bg"
  mkdir -p "$tmp/led" "$tmp/clm" "$tmp/bg"
  ok()  { pass=$((pass+1)); printf '  PASS  %s\n' "$1"; }
  no()  { fail=$((fail+1)); printf '  FAIL  %s -- %s\n' "$1" "${2:-}"; }
  run() { printf '%s' "$1" | "$self" 2>/dev/null; }
  has() { case "$2" in *"$1"*) return 0 ;; *) return 1 ;; esac; }

  printf 'inject-state.sh selftest\n'

  # 1. quiet turn, boring prompt -> print NOTHING (no context bloat)
  o="$(run '{"session_id":"s1","prompt":"hello"}')"
  [ -z "$o" ] && ok 'quiet turn prints nothing' || no 'quiet turn prints nothing' "$o"

  # 2. a CANNOT-TELL job is surfaced even though the prompt never asks
  printf 'crashed without sentinel\n' > "$tmp/bg/ghost.log"
  touch -d '1 hour ago' "$tmp/bg/ghost.log" 2>/dev/null || touch -t 200001010000 "$tmp/bg/ghost.log"
  o="$(run '{"session_id":"s1","prompt":"unrelated question"}')"
  has 'CANNOT-TELL' "$o" && ok 'CANNOT-TELL job surfaced unasked' || no 'CANNOT-TELL job surfaced unasked' "$o"

  # 3. ... and it is NOT reported as done
  has 'DONE' "$o" && no 'stale job must not read DONE' "$o" || ok 'stale job not reported DONE'

  # 4. a FINISHED job reports its real rc rather than a bare "done"
  printf '=== bg.sh EXIT=7 at T elapsed=1s ===\n' > "$tmp/bg/failed.log"
  o="$(run '{"session_id":"s1","prompt":"anything"}')"
  has 'DONE-FAILED' "$o" && ok 'failed job surfaced as DONE-FAILED' || no 'failed job surfaced as DONE-FAILED' "$o"

  # 5. warnings are surfaced
  printf '  - "it is running" unsupported\n' > "$tmp/clm/s1.warn"
  o="$(run '{"session_id":"s1","prompt":"next"}')"
  has 'UNSUPPORTED CLAIMS' "$o" && ok 'claim warnings surfaced' || no 'claim warnings surfaced' "$o"

  # 6. ... and shown only once (rotated away), so they cannot nag forever
  o="$(run '{"session_id":"s1","prompt":"next"}')"
  has 'UNSUPPORTED CLAIMS' "$o" && no 'warnings must not repeat' "$o" || ok 'warnings shown once then cleared'

  # 7. ledger tail appears ONLY when the prompt asks about status
  printf '{"ts":"T","tool":"Bash","ok":true,"arg":"task test"}\n' > "$tmp/led/s2.jsonl"
  o="$(run '{"session_id":"s2","prompt":"is it done yet?"}')"
  has 'RECENT TOOL CALLS' "$o" && ok 'ledger tail shown on status question' || no 'ledger tail shown on status question' "$o"
  has 'task test' "$o" && ok 'ledger tail contains the real command' || no 'ledger tail contains the real command' "$o"
  o="$(run '{"session_id":"s2","prompt":"write me a poem"}')"
  has 'RECENT TOOL CALLS' "$o" && no 'ledger tail must stay hidden otherwise' "$o" || ok 'ledger tail hidden on unrelated prompt'

  # 8. asking about a session that ran NOTHING says so explicitly, not silently
  o="$(run '{"session_id":"s9","prompt":"did you run it?"}')"
  has 'ledger is EMPTY' "$o" && ok 'empty ledger reported explicitly' || no 'empty ledger reported explicitly' "$o"

  # 9. output is capped even with a huge ledger
  local i
  for i in $(seq 1 300); do printf '{"ts":"T","tool":"Bash","ok":true,"arg":"c%s"}\n' "$i" >> "$tmp/led/s3.jsonl"; done
  o="$(run '{"session_id":"s3","prompt":"status?"}')"
  [ "$(printf '%s\n' "$o" | wc -l)" -le $((MAX_LINES + 4)) ] && ok 'output line-capped' \
    || no 'output line-capped' "$(printf '%s\n' "$o" | wc -l)"

  # 10. FAIL OPEN on garbage and on empty input
  printf 'garbage' | "$self" >/dev/null 2>&1
  [ "$?" -eq 0 ] && ok 'malformed input exits 0' || no 'malformed input exits 0'
  printf '' | "$self" >/dev/null 2>&1
  [ "$?" -eq 0 ] && ok 'empty input exits 0' || no 'empty input exits 0'

  # 11. a hostile session id cannot reach outside the claims dir
  printf 'x\n' > "$tmp/clm/.._.._etc_evil.warn"
  o="$(run '{"session_id":"../../etc/evil","prompt":"go"}')"
  has 'UNSUPPORTED CLAIMS' "$o" && ok 'session id sanitised to a flat filename' \
    || no 'session id sanitised to a flat filename' "$o"

  rm -rf "$tmp"
  printf 'inject-state.sh selftest: %d passed, %d failed\n' "$pass" "$fail"
  [ "$fail" -eq 0 ]
}

case "${1:-}" in --selftest) selftest; exit $? ;; esac
input="$(cat 2>/dev/null)" || exit 0
[ -n "${input:-}" ] || exit 0
emit "$input" 2>/dev/null
exit 0
