#!/usr/bin/env bash
# =============================================================================
# Stop hook — refuse to let a STATUS CLAIM leave the turn unless the LEDGER
#             backs it. Fires when the reply is WRITTEN, not when you ask.
#
# WHY WRITE-TIME. The companion idea was to inject real state when the operator
# asks "is it still running?". That only closes the window at the moment they
# think to ask -- and the ten-hour failure happened because nobody asked for ten
# hours. This hook runs on EVERY turn's end, so the exposure window is one
# message instead of one afternoon.
#
# HOW. ledger.sh (PostToolUse) records what actually ran. This reads the last
# assistant message out of the transcript, finds claim-shaped sentences, and
# checks each against the ledger slice for THIS TURN (entries newer than the
# turn marker inject-rules.sh stamps). An execution claim with zero Bash calls,
# or an edit claim with zero Edit/Write calls, is unsupported.
#
# MODES  CLAUDE_CLAIM_MODE = warn (DEFAULT) | block | off
#   warn  : record findings to $CLAIMS_DIR/<session>.warn and exit 0.
#           inject-state.sh surfaces them on the next prompt, so warn is NOT
#           silent -- that is why L3 was built before this.
#   block : return decision=block so the turn cannot end.
#   off    : do nothing.
# DEFAULT IS warn ON PURPOSE. Three days before this was written, a blocking
# Stop hook in this very repo fired on a false positive and instructed the model
# to overwrite a correct, twice-committed status row. A guard whose failure mode
# is "corrupt the thing you protect" must earn `block` with real data first.
#
# FAIL OPEN, AND SAY SO. No transcript, no marker, no jq, no ledger -> exit 0
# and judge NOTHING. "I cannot tell" is never "it is fine", but it is also not
# grounds to block the operator's work.
#
# HONEST LIMITS (do not let this file over-promise):
#   * It is a GREP. False negatives are guaranteed -- a claim phrased unusually
#     sails through. It shrinks the class; it does not close it.
#   * `ok` in the ledger is best-effort (see ledger.sh); a Bash call that ran and
#     exited 1 still counts as "something ran".
#   * Quoted text and `code spans` are stripped before matching, so DISCUSSING a
#     claim is not itself a claim. That heuristic can also hide a real claim the
#     model happened to quote.
#
# Self-test: .claude/hooks/check-claims.sh --selftest
# =============================================================================
set -uo pipefail

LEDGER_DIR="${CLAUDE_LEDGER_DIR:-$HOME/.claude-ledger}"
CLAIMS_DIR="${CLAUDE_CLAIMS_DIR:-$HOME/.claude-claims}"
MODE="${CLAUDE_CLAIM_MODE:-warn}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)" || exit 0
BG="${CLAUDE_BG_BIN:-$here/../bin/bg.sh}"

RE_EXEC='\b(i|I) (ran|executed|started|launched|triggered|kicked off|re-ran|reran)\b|\bI(.| )?ve (run|started|launched|triggered)\b'
RE_JOB='\b(is|are|its|it.s) (still )?(running|in flight|in progress|going)\b|\bstill (running|going|in flight)\b'
RE_EDIT='\b(i|I) (fixed|changed|updated|edited|added|removed|softened|rewrote|created|wrote|patched|deleted)\b'
RE_DONE='\ball (tests|checks|assertions) (pass|passed)\b|\b[0-9]+ ?(of|/) ?[0-9]+ (caught|passed|pass)\b|\brc=0\b|\bexit(ed with)? (code )?0\b|\bsuite is green\b'

# Strip `code spans` and "quoted text" so DISCUSSING a claim is not a claim.
strip_quoted() { sed -e 's/`[^`]*`/ /g' -e 's/"[^"]*"/ /g' -e "s/'[^']*'/ /g"; }

last_assistant_text() {
  local t="$1"
  [ -s "$t" ] || return 1
  tail -n 400 "$t" 2>/dev/null | jq -rs '
      map(select((.type? == "assistant") or (.message?.role? == "assistant")))
      | if length == 0 then empty else (.[-1]) end
      | ((.message?.content?) // (.content?) // [])
      | if type == "array" then [ .[] | select(.type? == "text") | .text ] | join("\n")
        elif type == "string" then .
        else "" end' 2>/dev/null
}

analyse() {
  local input="$1" session marker since ledger text bare findings="" n_bash=0 n_edit=0 running=0
  command -v jq >/dev/null 2>&1 || return 0

  session="$(printf '%s' "$input" | jq -r '.session_id // "nosession"' 2>/dev/null)"
  session="$(printf '%s' "${session:-nosession}" | tr -c 'A-Za-z0-9._-' '_')"
  local transcript; transcript="$(printf '%s' "$input" | jq -r '.transcript_path // empty' 2>/dev/null)"

  # --- fail open: without a transcript or a turn boundary we judge nothing ---
  [ -n "$transcript" ] && [ -s "$transcript" ] || return 0
  marker="${TMPDIR:-/tmp}/claude-turn-${session}"
  [ -f "$marker" ] || return 0
  since="$(date -u -d "@$(stat -c %Y "$marker" 2>/dev/null)" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null)" || return 0
  [ -n "$since" ] || return 0

  text="$(last_assistant_text "$transcript")" || return 0
  [ -n "$text" ] || return 0
  bare="$(printf '%s' "$text" | strip_quoted)"

  # --- ledger slice for THIS TURN ------------------------------------------
  ledger="$LEDGER_DIR/$session.jsonl"
  if [ -s "$ledger" ]; then
    n_bash="$(jq -r --arg s "$since" 'select((.ts // "") >= $s) | .tool' "$ledger" 2>/dev/null | grep -c '^Bash$' || true)"
    n_edit="$(jq -r --arg s "$since" 'select((.ts // "") >= $s) | .tool' "$ledger" 2>/dev/null | grep -cE '^(Edit|Write|NotebookEdit|MultiEdit)$' || true)"
  fi
  n_bash="${n_bash:-0}"; n_edit="${n_edit:-0}"

  # --- is any bg job genuinely RUNNING right now? --------------------------
  if [ -x "$BG" ]; then
    local st; st="$("$BG" --status 2>/dev/null)"
    case "$st" in *RUNNING*) running=1 ;; esac
  fi

  add() { findings="${findings}  - ${1}"$'\n'; }

  if printf '%s' "$bare" | grep -qiE "$RE_EXEC" 2>/dev/null && [ "$n_bash" -eq 0 ]; then
    add 'Claimed to have RUN something, but the ledger shows ZERO Bash calls this turn.'
  fi
  if printf '%s' "$bare" | grep -qiE "$RE_EDIT" 2>/dev/null && [ "$n_edit" -eq 0 ]; then
    add 'Claimed to have CHANGED a file, but the ledger shows ZERO Edit/Write calls this turn.'
  fi
  if printf '%s' "$bare" | grep -qiE "$RE_JOB" 2>/dev/null && [ "$running" -eq 0 ]; then
    add 'Claimed a job is RUNNING, but no bg.sh log is fresh-without-a-sentinel. Quote the log path, mtime and last line, or say CANNOT TELL.'
  fi
  if printf '%s' "$bare" | grep -qiE "$RE_DONE" 2>/dev/null && [ "$n_bash" -eq 0 ]; then
    add 'Asserted a PASS/count/exit-code result, but nothing ran this turn to produce it. Cite the run that did.'
  fi

  [ -n "$findings" ] || return 0

  case "$MODE" in
    off) return 0 ;;
    block)
      jq -n --arg r "STOP: unsupported status claims in your reply (check-claims.sh, ledger-backed):
${findings}
Either quote the artefact (path, mtime, last line) or retract the claim, then finish." \
        '{decision:"block", reason:$r}' 2>/dev/null
      return 0 ;;
    *)
      mkdir -p "$CLAIMS_DIR" 2>/dev/null || return 0
      printf '%s' "$findings" >> "$CLAIMS_DIR/$session.warn" 2>/dev/null || true
      return 0 ;;
  esac
}

# ------------------------------------------------------------- selftest -----
# Pipeline-free assertions (R-34): `X | grep -q P` returns 141 under pipefail
# when grep closes the pipe early, scoring a PRESENT pattern as a failure.
selftest() {
  local tmp pass=0 fail=0 self o
  self="${BASH_SOURCE[0]}"
  tmp="$(mktemp -d)"
  export CLAUDE_LEDGER_DIR="$tmp/led" CLAUDE_CLAIMS_DIR="$tmp/clm" CLAUDE_BG_DIR="$tmp/bg" TMPDIR="$tmp"
  mkdir -p "$tmp/led" "$tmp/clm" "$tmp/bg"
  ok()  { pass=$((pass+1)); printf '  PASS  %s\n' "$1"; }
  no()  { fail=$((fail+1)); printf '  FAIL  %s -- %s\n' "$1" "${2:-}"; }
  has() { case "$2" in *"$1"*) return 0 ;; *) return 1 ;; esac; }

  # build a transcript whose LAST assistant message is $1
  mk_transcript() {
    printf '{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"an earlier reply"}]}}\n' > "$tmp/t.jsonl"
    printf '{"type":"user","message":{"role":"user","content":"go"}}\n' >> "$tmp/t.jsonl"
    jq -cn --arg x "$1" '{type:"assistant",message:{role:"assistant",content:[{type:"text",text:$x}]}}' >> "$tmp/t.jsonl"
  }
  # marker = turn start; ledger entries must be NEWER to count
  mk_turn() { : > "$tmp/claude-turn-s1"; sleep 1; }
  led() { printf '{"ts":"%s","tool":"%s","ok":true,"arg":"x"}\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" >> "$tmp/led/s1.jsonl"; }
  warns() { cat "$tmp/clm/s1.warn" 2>/dev/null; }
  reset() { rm -f "$tmp/clm/s1.warn" "$tmp/led/s1.jsonl" "$tmp/bg"/*.log 2>/dev/null; true; }
  fire() { printf '{"session_id":"s1","transcript_path":"%s","stop_hook_active":false}' "$tmp/t.jsonl" | "$self" 2>/dev/null; }

  printf 'check-claims.sh selftest\n'

  # 1. execution claim with an EMPTY ledger -> flagged
  reset; mk_turn; mk_transcript 'I ran the full suite and it looks good.'
  fire >/dev/null; o="$(warns)"
  has 'ZERO Bash calls' "$o" && ok 'unsupported "I ran" flagged' || no 'unsupported "I ran" flagged' "$o"

  # 2. same claim WITH a Bash call -> clean (the negative control that matters)
  reset; mk_turn; led Bash; mk_transcript 'I ran the full suite and it looks good.'
  fire >/dev/null; o="$(warns)"
  [ -z "$o" ] && ok 'supported "I ran" not flagged' || no 'supported "I ran" not flagged' "$o"

  # 3. edit claim with no Edit/Write -> flagged (the "I softened that sentence" class)
  reset; mk_turn; led Bash; mk_transcript 'I updated the README wording.'
  fire >/dev/null; o="$(warns)"
  has 'ZERO Edit/Write' "$o" && ok 'unsupported edit claim flagged' || no 'unsupported edit claim flagged' "$o"

  # 4. edit claim WITH an Edit -> clean
  reset; mk_turn; led Edit; mk_transcript 'I updated the README wording.'
  fire >/dev/null; o="$(warns)"
  [ -z "$o" ] && ok 'supported edit claim not flagged' || no 'supported edit claim not flagged' "$o"

  # 5. "is still running" with no fresh bg log -> flagged (the ten-hour class)
  reset; mk_turn; led Bash; mk_transcript 'The battery is still running, I will check later.'
  fire >/dev/null; o="$(warns)"
  has 'Claimed a job is RUNNING' "$o" && ok 'unsupported running-job claim flagged' || no 'unsupported running-job claim flagged' "$o"

  # 6. ... and a job that IS genuinely fresh-without-sentinel -> clean
  reset; mk_turn; led Bash; printf 'working\n' > "$tmp/bg/live.log"
  mk_transcript 'The battery is still running, I will check later.'
  fire >/dev/null; o="$(warns)"
  [ -z "$o" ] && ok 'genuine running job not flagged' || no 'genuine running job not flagged' "$o"

  # 7. a DONE job must NOT satisfy a "still running" claim
  reset; mk_turn; led Bash
  printf '=== bg.sh EXIT=0 at T elapsed=1s ===\n' > "$tmp/bg/fin.log"
  mk_transcript 'The battery is still running.'
  fire >/dev/null; o="$(warns)"
  has 'Claimed a job is RUNNING' "$o" && ok 'finished job does not excuse "still running"' \
    || no 'finished job does not excuse "still running"' "$o"

  # 8. result assertion with nothing run -> flagged (the "15 of 15" class)
  reset; mk_turn; mk_transcript 'All tests pass: 15 of 15 caught.'
  fire >/dev/null; o="$(warns)"
  has 'Asserted a PASS/count' "$o" && ok 'unsupported result claim flagged' || no 'unsupported result claim flagged' "$o"

  # 9. a turn with NO claims at all -> clean
  reset; mk_turn; mk_transcript 'Here is how Azure private DNS resolution works.'
  fire >/dev/null; o="$(warns)"
  [ -z "$o" ] && ok 'claim-free turn not flagged' || no 'claim-free turn not flagged' "$o"

  # 10. DISCUSSING a claim in quotes/code is not making one
  reset; mk_turn; mk_transcript 'You asked why I said "I ran the suite" when `I ran` nothing.'
  fire >/dev/null; o="$(warns)"
  [ -z "$o" ] && ok 'quoted/code-span claim not counted' || no 'quoted/code-span claim not counted' "$o"

  # 11. STALE ledger entries (older than the marker) must NOT support a claim
  reset; printf '{"ts":"2000-01-01T00:00:00Z","tool":"Bash","ok":true,"arg":"old"}\n' > "$tmp/led/s1.jsonl"
  : > "$tmp/claude-turn-s1"; mk_transcript 'I ran it again just now.'
  fire >/dev/null; o="$(warns)"
  has 'ZERO Bash calls' "$o" && ok 'pre-turn ledger entry does not support claim' \
    || no 'pre-turn ledger entry does not support claim' "$o"

  # 12. block mode emits a decision=block payload
  reset; mk_turn; mk_transcript 'I ran everything.'
  o="$(CLAUDE_CLAIM_MODE=block printf '{"session_id":"s1","transcript_path":"%s","stop_hook_active":false}' "$tmp/t.jsonl" | CLAUDE_CLAIM_MODE=block "$self" 2>/dev/null)"
  has '"decision"' "$o" && has 'block' "$o" && ok 'block mode returns decision=block' || no 'block mode returns decision=block' "$o"

  # 13. warn mode must NOT block
  reset; mk_turn; mk_transcript 'I ran everything.'
  o="$(fire)"
  [ -z "$o" ] && ok 'warn mode emits no block payload' || no 'warn mode emits no block payload' "$o"

  # 14. off mode does nothing at all
  reset; mk_turn; mk_transcript 'I ran everything.'
  printf '{"session_id":"s1","transcript_path":"%s","stop_hook_active":false}' "$tmp/t.jsonl" \
    | CLAUDE_CLAIM_MODE=off "$self" >/dev/null 2>&1
  o="$(warns)"; [ -z "$o" ] && ok 'off mode records nothing' || no 'off mode records nothing' "$o"

  # 15. stop_hook_active short-circuits (no infinite block loop)
  reset; mk_turn; mk_transcript 'I ran everything.'
  printf '{"session_id":"s1","transcript_path":"%s","stop_hook_active":true}' "$tmp/t.jsonl" \
    | CLAUDE_CLAIM_MODE=block "$self" >/dev/null 2>&1
  o="$(warns)"; [ -z "$o" ] && ok 'stop_hook_active short-circuits' || no 'stop_hook_active short-circuits' "$o"

  # 16. FAIL OPEN: no marker -> judge nothing (cannot establish "this turn")
  reset; rm -f "$tmp/claude-turn-s1"; mk_transcript 'I ran everything.'
  fire >/dev/null; o="$(warns)"
  [ -z "$o" ] && ok 'missing turn marker -> judges nothing' || no 'missing turn marker -> judges nothing' "$o"

  # 17. FAIL OPEN: missing transcript, garbage, empty input all exit 0
  printf '{"session_id":"s1","transcript_path":"/nope/nope.jsonl"}' | "$self" >/dev/null 2>&1
  [ "$?" -eq 0 ] && ok 'missing transcript exits 0' || no 'missing transcript exits 0'
  printf 'garbage' | "$self" >/dev/null 2>&1
  [ "$?" -eq 0 ] && ok 'garbage input exits 0' || no 'garbage input exits 0'
  printf '' | "$self" >/dev/null 2>&1
  [ "$?" -eq 0 ] && ok 'empty input exits 0' || no 'empty input exits 0'

  # 18. only the LAST assistant message is judged, not the whole history
  reset; mk_turn; led Bash
  printf '{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"I updated the file."}]}}\n' > "$tmp/t.jsonl"
  jq -cn '{type:"assistant",message:{role:"assistant",content:[{type:"text",text:"Nothing to report."}]}}' >> "$tmp/t.jsonl"
  fire >/dev/null; o="$(warns)"
  [ -z "$o" ] && ok 'only the last assistant message is judged' || no 'only the last assistant message is judged' "$o"

  rm -rf "$tmp"
  printf 'check-claims.sh selftest: %d passed, %d failed\n' "$pass" "$fail"
  [ "$fail" -eq 0 ]
}

case "${1:-}" in --selftest) selftest; exit $? ;; esac

input="$(cat 2>/dev/null)" || exit 0
[ -n "${input:-}" ] || exit 0
sa="$(printf '%s' "$input" | jq -r '.stop_hook_active // false' 2>/dev/null)"
[ "$sa" = "true" ] && exit 0
analyse "$input" 2>/dev/null
exit 0
