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

# BOTH DIRECTIONS, and the second half is R-67's. Until that row the table was
# never empty, so "the heading must appear" was the whole requirement. R-67
# emptied it -- by teaching the idioms, not by relabelling the suites -- and a
# one-way check would then have demanded a NOT ENFORCED heading above an empty
# list, which is a false claim in the other direction. A heading for nothing is
# the same defect as silence about something.
if [ "${UNREAD_N:-0}" -gt 0 ]; then
  grep -qE '^negative_only: NOT ENFORCED' <<< "$SWEEP_OUT" \
    && check "and the sweep PRINTS them every run, rather than counting them as clean" 0 \
    || check "and the sweep PRINTS them every run, rather than counting them as clean" 1
else
  grep -qE '^negative_only: NOT ENFORCED' <<< "$SWEEP_OUT" \
    && check "and with no unreadable suite it prints no heading for an empty list" 1 \
    || check "and with no unreadable suite it prints no heading for an empty list" 0
fi

# -----------------------------------------------------------------------------
# THE OTHER WAY A SUITE CAN CARRY NO CLASSIFIED ASSERTION (R-67): it contains no
# pattern assertion at all. tests/test_report.sh asserts by diffing its output
# against a committed golden file byte for byte, which cannot pass against a
# traceback, an empty file or a typo the way an absence branch can -- so it is
# not a blind spot and listing it as an unreadable IDIOM was never true.
#
# IT IS STILL AN EXEMPTION FROM THE BLIND GATE, so it is counted and NAMED like
# every other one. An exemption route nobody counts is indistinguishable from a
# fail-open; that is finding F4, and a route added to fix one blind spot is
# exactly where the next one would hide. The tool DERIVES this from the scan --
# match_sites() counts sites BEFORE resolution, so a suite whose patterns all
# fail to resolve still counts as having assertions and stays blind.
# -----------------------------------------------------------------------------
SILENT_N="$(grep -oE '[0-9]+ assert no pattern at all' <<< "$SWEEP_OUT" | awk '{print $1}')"
[ -n "$SILENT_N" ] \
  && check "the banner COUNTS the suites that assert no pattern at all" 0 \
  || { printf '%s\n' "$SWEEP_OUT" | sed -n '1,2p' | sed 's/^/     /'
       check "the banner COUNTS the suites that assert no pattern at all" 1; }

if [ "${SILENT_N:-0}" -gt 0 ]; then
  grep -qE '^negative_only: NO PATTERN ASSERTION AT ALL' <<< "$SWEEP_OUT" \
    && check "...and NAMES them, so the exemption is reviewable rather than a number" 0 \
    || check "...and NAMES them, so the exemption is reviewable rather than a number" 1
else
  grep -qE '^negative_only: NO PATTERN ASSERTION AT ALL' <<< "$SWEEP_OUT" \
    && check "...and names none when there are none" 1 \
    || check "...and names none when there are none" 0
fi

# ...AND ITS MEMBERSHIP IS PINNED, exactly as DEFERRED's is, because this is an
# exemption that the tool GRANTS ITSELF. `UNREADABLE_IDIOM` was fail-closed: a
# suite with nothing classified went BLIND and the gate went red until a human
# taught the idiom or wrote a reason. `match_sites() == 0` grants the same
# exemption automatically and with no reason attached, and it only knows the
# four idioms this tool reads -- a suite asserting through `awk`, `expr`,
# `python3 -c`, `${OUT#*PAT}` or an absolute-path grep would report zero sites
# too. So the list is pinned to exactly the suites a human has looked at: a
# second one arriving here reddens THIS check, which is the guard, rather than
# being waved through as clean. Raise it deliberately, naming the suite.
SILENT_EXPECT='tests/test_report.sh'
SILENT_LISTED="$(printf '%s\n' "$SWEEP_OUT" \
  | awk '/^negative_only: NO PATTERN ASSERTION AT ALL/{f=1;next} f&&/^  /{print $1;next} f{exit}' \
  | sort | tr '\n' ' ' | sed 's/ $//')"
[ "$SILENT_LISTED" = "$SILENT_EXPECT" ] \
  && check "the silent list is EXACTLY the suites a human has looked at" 0 \
  || { printf '     listed [%s], pinned [%s]\n' "$SILENT_LISTED" "$SILENT_EXPECT"
       check "the silent list is EXACTLY the suites a human has looked at" 1; }

# EVERY SCANNED SUITE IS ACCOUNTED FOR BY THE THREE BUCKETS, not just by two.
# The silent suites are counted INSIDE `enforcing N`, which is honest only
# because they are named above; this pins that they cannot exceed it.
[ "${SILENT_N:-0}" -le "${ENF_N:-0}" ] \
  && check "the silent suites are a SUBSET of the enforced ones, not a fourth tier" 0 \
  || check "the silent suites are a SUBSET of the enforced ones, not a fourth tier" 1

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
# THE DEFERRAL IS CLOSED. R-65 split its measured residual and parked 25
# instances in tests/test_o07_retained.sh behind a DEFERRED entry naming R-66.
# R-66 closed them, so the entry is GONE and this asserts the table is EMPTY.
#
# THE R-65 FORM OF THIS BLOCK ASSERTED THE OPPOSITE -- that DEFERRED held
# exactly that one file, that the sweep named R-66, and that it was still
# carrying real instances. All three were SEEN RED once R-66's witnesses
# landed and before the entry was deleted, which is the only reason the
# assertion below is known to bite rather than assumed to: the staleness guard
# printed "if R-66 is done, DELETE the entry" and this is that deletion.
#
# A SECOND TIER IS WHAT THIS SUITE EXISTS TO FORBID, so emptying the table
# must not quietly retire the rules that BOUNDED it. The shape guard is
# therefore proven to still bite against a planted entry, below.
DEFER_FILES="$(cd "$SELF_DIR" && python3 - <<'EOF' 2>&1
import sys; sys.path.insert(0, "tests")
import negative_only
print("\n".join(sorted(negative_only.DEFERRED)))
EOF
)"
[ -z "$DEFER_FILES" ] \
  && check "the DEFERRED table is EMPTY -- the second tier is closed, not renamed" 0 \
  || { printf '     still parked: %s\n' "$DEFER_FILES"
       check "the DEFERRED table is EMPTY -- the second tier is closed, not renamed" 1; }

# ...and the sweep must say nothing about a deferral, because there is none.
# BOUND ONCE AND WITNESSED. Inverting this assertion is what turned it into a
# negative-only instance of the very family this suite gates -- the sweep
# reported it against this file within a minute of the edit -- and nothing can
# make the tool emit the header now that the table is empty, so a typo here
# would leave the check passing forever. The witness closes that route and
# nothing else.
P_DEFER_HDR='^negative_only: DEFERRED'
grep -qE "$P_DEFER_HDR" <<< "$SWEEP_OUT" \
  && { echo "     the sweep still prints a DEFERRED section with an empty table"
       check "and the sweep prints no DEFERRED section at all" 1; } \
  || check "and the sweep prints no DEFERRED section at all" 0
SAMPLE_DEFER_HDR='negative_only: DEFERRED -- these are REAL, UNCLOSED instances'
grep -qE "$P_DEFER_HDR" <<< "$SAMPLE_DEFER_HDR" \
  && check "WITNESS: and that pattern still matches the header it looks for" 0 \
  || check "WITNESS: and that pattern still matches the header it looks for" 1

# THE BOUND MUST OUTLIVE THE ENTRY. An empty table makes every rule about
# DEFERRED entries unreachable, so a regression in those rules would be
# invisible until the next author parks something -- which is exactly when a
# fail-open costs most. Plant a malformed entry in a COPY and require the
# tool's own selftest to reject it: no owning row, a negative ceiling and a
# reason too short to be one.
R64_DEFER_TMP="$(mktemp -d)"
cp "$SELF_DIR/tests/negative_only.py" "$R64_DEFER_TMP/negative_only.py"
python3 - "$R64_DEFER_TMP/negative_only.py" <<'EOF'
import sys
path = sys.argv[1]
src = open(path, encoding="utf-8").read()
planted = 'DEFERRED = {\n    "tests/planted.sh": {"row": "nope", "max": -1, "why": "short"},'
assert src.count("DEFERRED = {") == 1
open(path, "w", encoding="utf-8").write(src.replace("DEFERRED = {", planted, 1))
EOF
# THE CONTROL FIRST. `[ $? -ne 0 ]` alone is satisfied by ANY non-zero exit --
# a syntax error in the copy, a missing interpreter, a crash on an unrelated
# rule -- which is the shape this suite exists to gate, written into the suite
# itself (round-1 review of R-66, finding 7). So the UNMODIFIED copy must first
# be seen to pass: then a failure afterwards is attributable to the plant.
cp "$SELF_DIR/tests/negative_only.py" "$R64_DEFER_TMP/pristine.py"
( cd "$R64_DEFER_TMP" && python3 pristine.py --selftest ) >/dev/null 2>&1 \
  && check "CONTROL: the UNMODIFIED copy's selftest passes, so a later failure is the plant's" 0 \
  || check "CONTROL: the UNMODIFIED copy's selftest passes, so a later failure is the plant's" 1
( cd "$R64_DEFER_TMP" && python3 negative_only.py --selftest ) >/dev/null 2>&1
[ $? -ne 0 ] \
  && check "a malformed DEFERRED entry is STILL rejected, with the table empty" 0 \
  || check "a malformed DEFERRED entry is STILL rejected, with the table empty" 1
rm -rf "$R64_DEFER_TMP"

# -----------------------------------------------------------------------------
# WHAT `bindings()` MAY READ (R-68). A pattern this tool cannot resolve is not
# reported as uncovered -- `pattern_of` returns None and the grep is skipped
# entirely, so the assertion is not there at all. That is the invisible half of
# this gate, and it is asserted HERE as well as in `--selftest` because a
# selftest is a claim the tool makes about itself: weaken a case and the tool
# still passes its own suite.
#
# BOTH DIRECTIONS, because a rule with only its accepting half has never been
# seen to refuse anything.
R68_BIND="$(cd "$SELF_DIR" && python3 - <<'EOF' 2>&1
import sys; sys.path.insert(0, "tests")
from negative_only import bindings
src = "\n".join([
    r"P_ESC='a message naming \$TARGETS_FILE'",
    r"P_COMMENT='a quoted value'   # ...followed by a comment",
    r"P_HASH='issue #42 is not fixed'",
    'P_LIVE="$SOME_DIR/report.json"',
    'P_CAT="azurerm_key_vault""_secret"',
])
b = bindings(src)
for k in ("P_ESC", "P_COMMENT", "P_HASH", "P_LIVE", "P_CAT"):
    print(f"{k}={b.get(k, '<REFUSED>')}")
EOF
)"
grep -qxF 'P_ESC=a message naming \$TARGETS_FILE' <<< "$R68_BIND" \
  && check "an ESCAPED dollar resolves -- the value is determined, so the pattern is read" 0 \
  || { printf '%s\n' "$R68_BIND" | sed 's/^/     /'
       check "an ESCAPED dollar resolves -- the value is determined, so the pattern is read" 1; }
grep -qxF 'P_LIVE=<REFUSED>' <<< "$R68_BIND" \
  && check "...and a LIVE expansion is still refused, so no subject is invented" 0 \
  || check "...and a LIVE expansion is still refused, so no subject is invented" 1
grep -qxF 'P_COMMENT=a quoted value' <<< "$R68_BIND" \
  && check "a TRAILING COMMENT does not hide the binding, and is not part of the value" 0 \
  || check "a TRAILING COMMENT does not hide the binding, and is not part of the value" 1
grep -qxF 'P_HASH=issue #42 is not fixed' <<< "$R68_BIND" \
  && check "...and a '#' INSIDE the value is part of the pattern, not a comment" 0 \
  || check "...and a '#' INSIDE the value is part of the pattern, not a comment" 1
grep -qxF 'P_CAT=azurerm_key_vault_secret' <<< "$R68_BIND" \
  && check "adjacent quoted segments CONCATENATE, as the shell does" 0 \
  || check "adjacent quoted segments CONCATENATE, as the shell does" 1

# ...and the RESIDUE IS DERIVED BY THE RUN. R-68's own row cell said 677
# bindings were dropped for a `$`; the tree held 709 two days later. A figure
# that is printed by the thing it describes cannot go stale inside its own
# commit (STOPPING RULE 3), so the banner carries it and this asserts it is
# there, non-zero, and broken down by reason rather than lumped.
P_BIND_RESIDUE='^negative_only: [1-9][0-9]* assignment\(s\) name no fixed string'
grep -qE "$P_BIND_RESIDUE" <<< "$SWEEP_OUT" \
  && check "the sweep PRINTS how many assignments it could not resolve, derived" 0 \
  || check "the sweep PRINTS how many assignments it could not resolve, derived" 1
SAMPLE_BIND_RESIDUE='negative_only: 1241 assignment(s) name no fixed string, so no pattern of theirs is read: 1169 a live expansion'
grep -qE "$P_BIND_RESIDUE" <<< "$SAMPLE_BIND_RESIDUE" \
  && check "WITNESS: and that pattern still matches a real residue line" 0 \
  || check "WITNESS: and that pattern still matches a real residue line" 1
grep -qE 'a live expansion' <<< "$SWEEP_OUT" \
  && check "...and names a REASON, so the residue can be shrunk rather than only counted" 0 \
  || check "...and names a REASON, so the residue can be shrunk rather than only counted" 1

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
