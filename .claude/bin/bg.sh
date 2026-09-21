#!/usr/bin/env bash
# =============================================================================
# bg.sh — run a command so that "did it finish, and did it succeed?" is a FILE
#         READ with THREE outcomes, never an inference from a process table.
#
# WHY THIS EXISTS. A background job that crashed looks identical to one still
# running if you ask the process table — and `pgrep -f` matches the asking
# command's own argv, so the classic wait-loop finds itself and waits forever.
# That exact shape cost ten hours on N-03 while the job's log said, on line one,
# that it had died two seconds after launch. See R-30, "WAIT ON THE ARTEFACT".
#
# THE CONTRACT: an EXIT trap writes a sentinel line NO MATTER HOW THE COMMAND
# ENDS — success, non-zero, or a signal. So the log answers with three states:
#     sentinel present            -> DONE, with the real rc
#     no sentinel, log fresh      -> RUNNING
#     no sentinel, log stale      -> CANNOT TELL   <-- the branch that was missing
# "Cannot tell" is a first-class answer. It is what SIGKILL (which no trap can
# catch), a disk-full, or a hypervisor stop look like, and reporting it as
# "finished" is the specific lie this script exists to make impossible.
#
# USAGE
#   bg.sh <name> -- <command...>     run it, log it, always leave a sentinel
#   bg.sh --status [name]            report state of one job, or all of them
#   bg.sh --selftest                 prove the contract holds
#
# Run it in the background from the CALLER (Claude Code's run_in_background, or
# a trailing &). bg.sh itself stays in the foreground of its own process so the
# trap is guaranteed to fire.
#
# Logs: $CLAUDE_BG_DIR, default ~/.claude-bg. Outside the repo on purpose —
# runtime data, never committed.
# =============================================================================
set -uo pipefail

BG_DIR="${CLAUDE_BG_DIR:-$HOME/.claude-bg}"
SENTINEL_RE='^=== bg\.sh EXIT='
FRESH_SECS="${CLAUDE_BG_FRESH_SECS:-120}"

iso() { date -u +%Y-%m-%dT%H:%M:%SZ; }

# ---------------------------------------------------------------- status ----
# Prints: "<STATE> <name> rc=<n|-> mtime=<iso> log=<path>" then last 2 lines.
status_one() {
  local name="$1" log="$BG_DIR/$1.log" now age rc line
  if [ ! -f "$log" ]; then
    printf 'NO-LOG      %-22s log=%s\n' "$name" "$log"
    return 0
  fi
  now="$(date +%s)"
  age=$(( now - $(stat -c %Y "$log" 2>/dev/null || echo "$now") ))
  if line="$(grep -a -m1 "$SENTINEL_RE" "$log" 2>/dev/null)"; then
    rc="$(printf '%s' "$line" | sed -n 's/.*EXIT=\([0-9]*\).*/\1/p')"
    if [ "${rc:-1}" = "0" ]; then
      printf 'DONE-OK     %-22s rc=%s age=%ss log=%s\n' "$name" "$rc" "$age" "$log"
    else
      printf 'DONE-FAILED %-22s rc=%s age=%ss log=%s\n' "$name" "$rc" "$age" "$log"
    fi
  elif [ "$age" -lt "$FRESH_SECS" ]; then
    printf 'RUNNING     %-22s rc=-  age=%ss log=%s\n' "$name" "$age" "$log"
  else
    printf "CANNOT-TELL %-22s rc=-  age=%ss log=%s  <-- no sentinel and stale; do NOT call this finished\n" \
      "$name" "$age" "$log"
  fi
  sed -e 's/^/              | /' <(tail -n 2 "$log" 2>/dev/null) 2>/dev/null
}

status_all() {
  local found=0 f
  [ -d "$BG_DIR" ] || { printf 'no background jobs (%s does not exist)\n' "$BG_DIR"; return 0; }
  for f in "$BG_DIR"/*.log; do
    [ -e "$f" ] || continue
    found=1
    status_one "$(basename "$f" .log)"
  done
  [ "$found" = "1" ] || printf 'no background jobs in %s\n' "$BG_DIR"
}

# ------------------------------------------------------------------ run -----
run_job() {
  local name="$1"; shift
  mkdir -p "$BG_DIR" || { printf 'bg.sh: cannot create %s\n' "$BG_DIR" >&2; return 2; }
  local log="$BG_DIR/$name.log"
  [ -f "$log" ] && mv -f "$log" "$log.prev" 2>/dev/null

  local start; start="$(date +%s)"
  # The trap is the whole point: it fires on normal exit AND on caught signals.
  # shellcheck disable=SC2064
  trap "rc=\$?; printf '=== bg.sh EXIT=%s at %s elapsed=%ss ===\n' \"\$rc\" \"\$(iso)\" \"\$(( \$(date +%s) - $start ))\" >> '$log'; exit \$rc" EXIT
  trap 'exit 143' TERM
  trap 'exit 130' INT

  {
    printf '=== bg.sh START %s pid=%s ===\n' "$(iso)" "$$"
    printf '=== bg.sh CMD   %s\n' "$*"
  } >> "$log"

  printf '%s\n' "$log"          # tell the caller where to look, immediately
  "$@" >> "$log" 2>&1
}

# ------------------------------------------------------------- selftest -----
selftest() {
  local tmp pass=0 fail=0 st
  tmp="$(mktemp -d)"; export CLAUDE_BG_DIR="$tmp"
  local self="${BASH_SOURCE[0]}"
  ok()  { pass=$((pass+1)); printf '  PASS  %s\n' "$1"; }
  # pipeline-free: `X | grep -q P` returns 141 under pipefail when grep closes
  # the pipe early, scoring a PRESENT pattern as a failure (R-34). Match a
  # captured string with `case` instead.
  has() { case "$2" in *"$1"*) return 0 ;; *) return 1 ;; esac; }
  no()  { fail=$((fail+1)); printf '  FAIL  %s -- %s\n' "$1" "${2:-}"; }

  printf 'bg.sh selftest\n'

  # 1. success writes EXIT=0
  "$self" t_ok -- true >/dev/null 2>&1
  grep -qa '^=== bg\.sh EXIT=0 ' "$tmp/t_ok.log" && ok 'rc=0 writes EXIT=0 sentinel' \
    || no 'rc=0 writes EXIT=0 sentinel' "$(tail -1 "$tmp/t_ok.log" 2>/dev/null)"

  # 2. failure writes the REAL rc, not 0
  "$self" t_fail -- sh -c 'exit 7' >/dev/null 2>&1
  grep -qa '^=== bg\.sh EXIT=7 ' "$tmp/t_fail.log" && ok 'rc=7 writes EXIT=7 sentinel' \
    || no 'rc=7 writes EXIT=7 sentinel' "$(tail -1 "$tmp/t_fail.log" 2>/dev/null)"

  # 3. SIGTERM still writes a sentinel -- the crash case
  "$self" t_term -- sleep 30 >/dev/null 2>&1 &
  local bgpid=$!
  local w=0; while [ ! -f "$tmp/t_term.log" ] && [ "$w" -lt 50 ]; do sleep 0.1; w=$((w+1)); done
  sleep 0.3; kill -TERM "$bgpid" 2>/dev/null; wait "$bgpid" 2>/dev/null
  grep -qa '^=== bg\.sh EXIT=143 ' "$tmp/t_term.log" && ok 'SIGTERM writes EXIT=143 sentinel' \
    || no 'SIGTERM writes EXIT=143 sentinel' "$(tail -1 "$tmp/t_term.log" 2>/dev/null)"

  # 4/5. Command output lands in the log.
  #  THESE TESTS MUST IGNORE THE HEADER LINES. bg.sh echoes the command into a
  #  "=== bg.sh CMD ===" line, so a naive `grep needle log` matches the ECHOED
  #  COMMAND rather than the captured output -- both of these assertions were
  #  originally vacuous and could not fail. A mutation that dropped `2>&1`
  #  entirely survived them, which is how it was found.
  local body
  "$self" t_out -- sh -c 'echo hello-from-job' >/dev/null 2>&1
  body="$(grep -av '^=== bg\.sh ' "$tmp/t_out.log" 2>/dev/null)"
  has 'hello-from-job' "$body" && ok 'stdout captured in log (header lines excluded)' \
    || no 'stdout captured in log (header lines excluded)' "$body"

  "$self" t_err -- sh -c 'echo oops >&2' >/dev/null 2>&1
  body="$(grep -av '^=== bg\.sh ' "$tmp/t_err.log" 2>/dev/null)"
  has 'oops' "$body" && ok 'stderr captured in log (header lines excluded)' \
    || no 'stderr captured in log (header lines excluded)' "$body"

  # 6. --status reads DONE-OK / DONE-FAILED correctly
  st="$("$self" --status t_ok)"
  has 'DONE-OK' "$st"     && ok 'status: DONE-OK'     || no 'status: DONE-OK' "$st"
  st="$("$self" --status t_fail)"
  has 'DONE-FAILED' "$st" && ok 'status: DONE-FAILED' || no 'status: DONE-FAILED' "$st"
  has 'rc=7' "$st"        && ok 'status carries the real rc' || no 'status carries the real rc' "$st"

  # 7. fresh log, no sentinel -> RUNNING
  printf 'still going\n' > "$tmp/t_run.log"
  st="$("$self" --status t_run)"
  has 'RUNNING' "$st" && ok 'status: RUNNING (fresh, no sentinel)' || no 'status: RUNNING (fresh, no sentinel)' "$st"

  # 8. THE CRITICAL ONE: stale log, no sentinel -> CANNOT-TELL, never DONE
  printf 'died without a trap\n' > "$tmp/t_stale.log"
  touch -d '1 hour ago' "$tmp/t_stale.log" 2>/dev/null || touch -t 200001010000 "$tmp/t_stale.log"
  st="$("$self" --status t_stale)"
  has 'CANNOT-TELL' "$st" && ok 'status: CANNOT-TELL (stale, no sentinel)' \
    || no 'status: CANNOT-TELL (stale, no sentinel)' "$st"
  has 'DONE' "$st" && no 'stale log must NOT read as DONE' "$st" || ok 'stale log does NOT read as DONE'

  # 9. missing log is explicit, not silence
  st="$("$self" --status t_absent)"
  has 'NO-LOG' "$st" && ok 'status: NO-LOG for absent job' || no 'status: NO-LOG for absent job' "$st"

  # 10. usage errors are loud, not silent no-ops
  "$self" >/dev/null 2>&1;            [ "$?" -ne 0 ] && ok 'no args -> non-zero' || no 'no args -> non-zero'
  "$self" onlyname >/dev/null 2>&1;   [ "$?" -ne 0 ] && ok 'missing -- -> non-zero' || no 'missing -- -> non-zero'
  # M8 gap: `bg.sh name echo hi` (no --) previously ran the command anyway
  "$self" t_nodash echo hi >/dev/null 2>&1
  [ "$?" -ne 0 ] && ok 'non-"--" separator refused' || no 'non-"--" separator refused'
  [ ! -f "$tmp/t_nodash.log" ] && ok 'refused command left no log' || no 'refused command left no log'

  # 11. a previous log is rotated, not silently clobbered
  "$self" t_rot -- true >/dev/null 2>&1
  "$self" t_rot -- true >/dev/null 2>&1
  [ -f "$tmp/t_rot.log.prev" ] && ok 'previous log rotated to .prev' || no 'previous log rotated to .prev'

  rm -rf "$tmp"
  printf 'bg.sh selftest: %d passed, %d failed\n' "$pass" "$fail"
  [ "$fail" -eq 0 ]
}

# ------------------------------------------------------------------ main ----
case "${1:-}" in
  --selftest) selftest; exit $? ;;
  --status)   if [ -n "${2:-}" ]; then status_one "$2"; else status_all; fi; exit 0 ;;
  ""|-h|--help)
    printf 'usage: bg.sh <name> -- <command...>\n       bg.sh --status [name]\n       bg.sh --selftest\n' >&2
    exit 2 ;;
esac

name="$1"; shift
[ "${1:-}" = "--" ] || { printf 'bg.sh: expected -- after the job name\n' >&2; exit 2; }
shift
[ "$#" -gt 0 ] || { printf 'bg.sh: no command given\n' >&2; exit 2; }
run_job "$name" "$@"
