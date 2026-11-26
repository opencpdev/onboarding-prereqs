#!/usr/bin/env bash
# =============================================================================
# tests/test_r64_negative_only.sh — the gate for tests/negative_only.py (R-64,
# widened to the whole tree at R-65).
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

# -----------------------------------------------------------------------------
# SCOPE. R-64 enforced two named suites and reported the rest; R-65 removed the
# list entirely, so every tracked suite fails this gate and the ALLOWLIST is the
# only exemption.
#
# ASSERTED FROM THE TOOL'S OUTPUT, NOT FROM ITS SOURCE TEXT. The first version
# of these checks grepped negative_only.py for filenames -- which also appear in
# its ALLOWLIST keys and its docstring, so review emptied the enforced set
# entirely, left those greps green, and demoted a planted instance to a REPORTED
# line with the gate still exiting 0. That is this row's own family, in the
# guard written to stop it.
# -----------------------------------------------------------------------------
# THE BANNER'S TWO NUMBERS MUST AGREE, AND THEY MUST BE READ AS NUMBERS.
# This grepped for the literal `enforcing: ALL OF THEM` until R-65 round 1
# narrowed the tool's pathspec by one token and watched that sentence stay true
# while a planted instance went unenforced -- a sentence that survives the
# shrinking of the thing it describes is not a check. The tool now counts
# inside its own loop and prints `enforcing N of M`; this reads both and
# requires them equal, so dropping a suite moves N and reddens here.
# `| sed -n '1,1p'`, NOT `| head -1`: under `set -o pipefail` head can exit
# before draining stdin, the producer takes SIGPIPE, and the pipeline returns
# 141 WITH THE PATTERN PRESENT -- a red assertion for a string that is there.
# check_refs.py rejected this line on sight (R-35).
ENF_LINE="$(grep -oE 'enforcing [0-9]+ of [0-9]+' <<< "$SWEEP_OUT" | sed -n '1,1p')"
ENF_N="$(awk '{print $2}' <<< "$ENF_LINE")"
ENF_M="$(awk '{print $4}' <<< "$ENF_LINE")"
UNREAD_N="$(grep -oE '[0-9]+ assert in an idiom this tool cannot read' <<< "$SWEEP_OUT" | awk '{print $1}')"
[ -n "$ENF_N" ] && [ -n "$UNREAD_N" ] && [ "$ENF_N" -gt 0 ] \
  && [ "$((ENF_N + UNREAD_N))" -eq "$ENF_M" ] \
  && check "the banner ACCOUNTS FOR EVERY SCANNED SUITE: enforced + unreadable = scanned" 0 \
  || { printf '%s\n' "$SWEEP_OUT" | sed -n '1,3p' | sed 's/^/     /'
       check "the banner ACCOUNTS FOR EVERY SCANNED SUITE: enforced + unreadable = scanned" 1; }

# ...AND EVERY UNREADABLE SUITE IS NAMED, with its idiom. Round 2 found that
# the blind gate could not fire for precisely the suites where the limit bites:
# the test was `if found and classified == 0`, and round 2's own SKIP rules had
# emptied those suites of visible greps, so they left the BLIND list by
# becoming INVISIBLE rather than readable. Two vacuous assertions planted in
# that idiom -- one `has`, one `case` -- passed the whole gate.
UNREAD_LISTED="$(cd "$SELF_DIR" && python3 - <<'EOF' 2>&1
import sys; sys.path.insert(0, "tests")
import negative_only
print(len(negative_only.UNREADABLE_IDIOM))
EOF
)"
[ "$UNREAD_N" = "$UNREAD_LISTED" ] \
  && check "and the count matches UNREADABLE_IDIOM exactly -- no suite is silently unread" 0 \
  || { printf '     banner says %s, the table holds %s\n' "$UNREAD_N" "$UNREAD_LISTED"
       check "and the count matches UNREADABLE_IDIOM exactly -- no suite is silently unread" 1; }

grep -qE '^negative_only: NOT ENFORCED' <<< "$SWEEP_OUT" \
  && check "and the sweep PRINTS them every run, rather than counting them as clean" 0 \
  || check "and the sweep PRINTS them every run, rather than counting them as clean" 1

# ...and SET EQUALITY against a pathspec DERIVED HERE, independently of the
# tool. Equal counts prove no suite was dropped only if both sides count the
# same universe: a tool that scanned 34 OTHER files would print 34 as happily.
EXPECTED_SUITES="$(cd "$SELF_DIR" && git ls-files 'tests/*.sh' | sort)"
ACTUAL_SUITES="$(cd "$SELF_DIR" && python3 "$TOOL" --list-scanned 2>&1 | sort)"
if [ "$EXPECTED_SUITES" = "$ACTUAL_SUITES" ]; then
  check "and the scanned set EQUALS this suite's own independent git ls-files" 0
else
  diff <(printf '%s\n' "$EXPECTED_SUITES") <(printf '%s\n' "$ACTUAL_SUITES") | sed 's/^/     /'
  check "and the scanned set EQUALS this suite's own independent git ls-files" 1
fi

# ...and R-64's two-tier scope must be GONE, not merely unused.
grep -qF 'REPORTED (not enforced' <<< "$SWEEP_OUT" \
  && check "and no instance is printed-but-forgiven any more" 1 \
  || check "and no instance is printed-but-forgiven any more" 0

# ...and that pattern still matches the sentence it forbids, so the check above
# can fail. Without this, deleting the word REPORTED from the tool would read
# as a pass (R-65's own PATTERN WITNESS idiom, applied to this suite).
grep -qF 'REPORTED (not enforced' <<< "negative_only: REPORTED (not enforced -- outside scope):" \
  && check "...and that wording still matches a real two-tier banner" 0 \
  || check "...and that wording still matches a real two-tier banner" 1

# -----------------------------------------------------------------------------
# THE DEFERRAL. R-65 split its measured residual: this row closed the scanner
# and the rest of the tree, and R-66 owns tests/test_o07_retained.sh.
#
# THAT IS A SECOND TIER, AND A SECOND TIER IS WHAT THE CHECKS ABOVE EXIST TO
# FORBID. The difference is not the word DEFERRED -- it is that this one is
# BOUNDED AND SELF-LIQUIDATING, and these assertions are what make that true
# rather than merely claimed. Membership is pinned EXACTLY: a second file
# cannot join it quietly, and when R-66 closes, deleting its instances without
# deleting the entry reddens here.
DEFER_FILES="$(cd "$SELF_DIR" && python3 - <<'EOF' 2>&1
import sys; sys.path.insert(0, "tests")
import negative_only
print("\n".join(sorted(negative_only.DEFERRED)))
EOF
)"
[ "$DEFER_FILES" = "tests/test_o07_retained.sh" ] \
  && check "the DEFERRED table holds EXACTLY tests/test_o07_retained.sh, nothing more" 0 \
  || { printf '     got: %s\n' "$DEFER_FILES"
       check "the DEFERRED table holds EXACTLY tests/test_o07_retained.sh, nothing more" 1; }

grep -qE 'R-66' <<< "$SWEEP_OUT" \
  && check "and the sweep NAMES the row that owns it, every run, unasked" 0 \
  || check "and the sweep NAMES the row that owns it, every run, unasked" 1

# ...and the deferral is pinned on the INSTANCE axis, not only the file axis.
# Round 2 appended a fresh negative-only assertion to the deferred suite and
# the gate stayed at 16 passed, 0 failed: a file that can absorb unlimited new
# instances is an amnesty zone, which is R-64's fail-open narrowed rather than
# abolished.
grep -qE 'ceiling [0-9]+' <<< "$SWEEP_OUT" \
  && check "and the deferral carries an INSTANCE CEILING, so new instances cannot be added free" 0 \
  || check "and the deferral carries an INSTANCE CEILING, so new instances cannot be added free" 1

# ...and the deferral must still be DOING something. An empty DEFERRED section
# with the table still populated means R-66's instances are closed and the
# entry is stale -- which must redden, not pass, or the second tier outlives
# the work it was created to park.
grep -qE '^negative_only: DEFERRED' <<< "$SWEEP_OUT" \
  && check "and it is still carrying real instances, so the entry is not stale" 0 \
  || { echo "     the DEFERRED table is populated but the sweep deferred nothing:"
       echo "     if R-66 is done, DELETE the entry from tests/negative_only.py"
       check "and it is still carrying real instances, so the entry is not stale" 1; }

# THE PATHSPEC MUST STILL REACH THE FILES. `scanned 34` proves a count, not a
# membership: a pathspec that found 34 OTHER files would print the same line.
# These five are named because each was a measured instance of this family --
# the two R-64 closed, and three R-65 closed that the narrower scope had only
# ever reported.
SCANNED_OUT="$(cd "$SELF_DIR" && python3 "$TOOL" --list-scanned 2>&1)"
for _s in tests/test_r45_shell_surface.sh tests/test_r57_python_surface.sh \
          tests/test_validate.sh tests/test_m11_ci.sh tests/test_preflight.sh; do
  grep -qxF "$_s" <<< "$SCANNED_OUT" \
    && check "in scope: $_s" 0 \
    || check "in scope: $_s" 1
done

# ...and it must have READ something. A pathspec typo made the tool scan NO
# files and print the same clean verdict as a swept tree.
grep -qE '^negative_only: scanned [1-9][0-9]* tracked ' <<< "$SWEEP_OUT" \
  && check "and it scanned a non-zero number of suites, rather than matching nothing" 0 \
  || check "and it scanned a non-zero number of suites, rather than matching nothing" 1

echo
echo "test_r64_negative_only: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
