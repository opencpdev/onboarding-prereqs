#!/usr/bin/env bash
# =============================================================================
# tests/test_r64_negative_only.sh — the gate for tests/negative_only.py (R-64).
#
# WHY THIS SUITE EXISTS. R-57, R-59, R-60 and R-63 each closed one instance of
# a single defect: an assertion whose string NOTHING requires the tool under
# test to emit. Such an assertion passes against a traceback, an empty file, a
# refusal, or a run that read nothing -- and against a typo in its own pattern,
# which is how it goes on passing forever. Each instance was found by a reviewer
# looking at the item in front of it, so the row kept being refiled. The shape
# is mechanical, so R-64 derives it instead of waiting for the next review.
#
# This suite runs the enumerator over the real tree and requires it to be
# CLEAN. If it ever fails here, the fix is to give the named string a positive
# -- something that requires the tool to emit it -- or to add it to the
# enumerator's ALLOWLIST with a reason that says why no positive is possible.
#
# The enumerator's OWN witness is `--selftest`, and it runs first: a tool that
# cannot classify its own cases cannot vouch for a clean scan, and a scanner
# that silently matches nothing reports exactly the same "OK" as a clean tree.
# That is the same reason gate [3/3] of scripts/lint.sh probes check_refs.
#
# NOT PROVEN HERE, deliberately: that planting a new negative-only assertion in
# a tracked suite FAILS the gate. That probe edits tracked files and restores
# them by digest, which belongs in a battery rather than in a suite the whole
# tree runs -- /home/ubuntu/.claude-bg/r64_bite.log is the record.
#
# Usage: bash tests/test_r64_negative_only.sh
# =============================================================================
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TOOL="$SELF_DIR/tests/negative_only.py"

pass=0
fail=0
check() {
  local desc="$1" result="$2"
  if [ "$result" -eq 0 ]; then echo "PASS: $desc"; pass=$((pass + 1))
  else echo "FAIL: $desc"; fail=$((fail + 1)); fi
}
die() { echo "FATAL: $*" >&2; exit 99; }

[ -r "$TOOL" ] || die "the enumerator is missing: $TOOL"
command -v python3 >/dev/null 2>&1 || die "python3 is not on PATH"

# -----------------------------------------------------------------------------
# The tool's own witness, first. An ABSENT or truncated checker exits 0 printing
# nothing, which reads identically to a clean tree.
# -----------------------------------------------------------------------------
SELFTEST_OUT="$(cd "$SELF_DIR" && python3 "$TOOL" --selftest 2>&1)"
_selftest_rc=$?

[ "$_selftest_rc" -eq 0 ] \
  && check "the enumerator passes its own --selftest" 0 \
  || { printf '%s\n' "$SELFTEST_OUT" | sed 's/^/     /'
       check "the enumerator passes its own --selftest" 1; }

# ...and the selftest must have actually RUN. A zero-byte tool exits 0 and says
# nothing, so the summary line is the signal, exactly as `opa test`'s is.
case "$SELFTEST_OUT" in
  *"case(s), 0 failure(s)"*) check "and its summary line proves it ran, rather than exiting 0 silently" 0 ;;
  *) check "and its summary line proves it ran, rather than exiting 0 silently" 1 ;;
esac

# -----------------------------------------------------------------------------
# The sweep itself, over the real tree.
# -----------------------------------------------------------------------------
SWEEP_OUT="$(cd "$SELF_DIR" && python3 "$TOOL" 2>&1)"
_sweep_rc=$?

[ "$_sweep_rc" -eq 0 ] \
  && check "no enforced suite asserts a string that nothing requires to be emitted" 0 \
  || { printf '%s\n' "$SWEEP_OUT" | sed 's/^/     /'
       check "no enforced suite asserts a string that nothing requires to be emitted" 1; }

# The two suites R-64 closed must still be IN scope. Narrowing ENFORCED would
# turn this suite green while removing everything it checks -- the fail-open
# this whole family is made of, one level up.
#
# ASSERTED FROM THE TOOL'S OUTPUT, NOT FROM ITS SOURCE TEXT. The first version
# of these two checks grepped negative_only.py for the filenames -- which also
# appear in its ALLOWLIST keys and its docstring, so review emptied ENFORCED
# entirely, left those greps green, and demoted a planted instance to a
# REPORTED line with the gate still exiting 0. That is this row's own family,
# in the guard written to stop it. The tool now prints what it is enforcing,
# derived from the value, and this reads that.
_ENFORCING="$(printf '%s\n' "$SWEEP_OUT" | sed -n 's/^negative_only: scanned .*enforcing: //p')"

case "$_ENFORCING" in
  *tests/test_r45_shell_surface.sh*) check "and the shell surface suite is still enforced, not quietly dropped" 0 ;;
  *) echo "     enforcing: ${_ENFORCING:-<no inventory line at all>}"
     check "and the shell surface suite is still enforced, not quietly dropped" 1 ;;
esac

case "$_ENFORCING" in
  *tests/test_r57_python_surface.sh*) check "and so is the python one" 0 ;;
  *) check "and so is the python one" 1 ;;
esac

# ...and it must have READ something. A pathspec typo made the tool scan NO
# files and print the same clean verdict as a swept tree.
grep -qE '^negative_only: scanned [1-9][0-9]* tracked suite' <<< "$SWEEP_OUT" \
  && check "and it scanned a non-zero number of suites, rather than matching nothing" 0 \
  || check "and it scanned a non-zero number of suites, rather than matching nothing" 1

echo
echo "test_r64_negative_only: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
