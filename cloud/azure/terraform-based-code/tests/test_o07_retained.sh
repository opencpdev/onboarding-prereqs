#!/usr/bin/env bash
# =============================================================================
# tests/test_o07_retained.sh — O-07 (PRD R-8, PRD.md:371): the RUN REPORT must
# surface RETAINED resources.
#
# R-8 names two surfaces. The plan-time `check` block is pinned natively in
# tests/retained.tftest.hcl; this suite pins the other one.
#
# WHY THE REPORT MATTERS MORE THAN THE CHECK HERE. The advisory is deliberately
# scoped (see local.retained_levels_surfaced — an advisory that fires on every
# ordinary config is ignored). The report carries no such constraint: it is
# read ON REQUEST, so it lists EVERY retain, including the ones the advisory
# stays silent on: a sugar- or defaults-reached retain that states NOTHING.
# SCOPE NAME CORRECTED while closing R-52 and PRE-EXISTING to it: this said
# "scoped to EXPLICIT retains (see local.retained_levels_explicit)", which E-2
# made false when it re-pointed the check at the union of explicit and
# stated-deployed retains. R-52 pointed the egress advisory at that same union,
# so the explicit list is now the scope of no check at all. If the report missed those,
# R-8's "costs money and drifts silently" would have no surface at all.
#
# THE REGRESSION THAT MATTERS: a config with NOTHING retained must produce a
# byte-identical report to before this item. tests/test_report.sh diffs two
# committed golden files; CASE 3 below states that invariant in this suite too,
# so a future edit cannot quietly start emitting an empty section.
#
# TIMEOUTS IN THIS FILE ARE 30s, NOT 5-10s, AND THE REASON IS A MEASUREMENT.
# ROUND 15 reported one unreproduced flake: two back-to-back runs of one
# mutated tree scored 164/2 and then 163/3, with 8 further mutant runs and 28
# baseline runs all stable, including 12 run as concurrent pairs on a 2-core
# box. The only load-sensitive mechanism anyone could identify is the `timeout`
# bound on the hang guards. Every one of those guards exists to catch a HANG,
# so the bound only has to be shorter than a human's patience, not tight --
# a 5s bound buys nothing and can fire on a loaded box, which looks exactly
# like the defect it is testing for. Raised to 30s. THIS IS A MITIGATION, NOT
# A DIAGNOSIS: the cause was never reproduced, and saying so is the point --
# round-12 F1 was a real non-determinism in this same suite, found only
# because someone ran it repeatedly rather than once.
# CASES: 1-34 — (plus 23b, 25b and 25c) see the banners below. Declared here because tests/check_refs.py
# resolves every `CASE n` citation in this file against this line; without it
# every citation reads as `case(unqualified)` and the lint gate fails. That is
# the checker working: a CASE number that names nothing is a comment that lies.
#
# WRITTEN BEFORE THE IMPLEMENTATION AND EXPECTED TO FAIL.
# =============================================================================
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

pass=0

# ROUND-17 FINDING 5 -- TEMP DIRECTORIES WERE LEAKED, AND COUNTING PAIRS OF
# `mktemp -d`/`rm -rf` IS NOT THE FIX.
# Measured by the reviewer: 11 directories left behind by ONE run, and
# tests/mutate_o07.py runs this suite fifteen times, so a single sweep left
# 150+ directories in the operator's /tmp. Several arms legitimately cannot
# clean up inline -- an arm that FAILS skips its own `rm -rf`, which is
# exactly when the directory is most interesting and most likely to be
# orphaned. A trap removes every one of them however the arm ended, and
# cannot drift out of step with the next `mktemp -d` somebody adds.
# `mktemp -d` honours TMPDIR, so this is also the mechanism that keeps a
# long-TMPDIR run (round-17 F4) from accumulating.
O7_TMPDIRS=()
o7_mktemp_d() { local _d; _d="$(mktemp -d)"; O7_TMPDIRS+=("$_d"); printf '%s' "$_d"; }
o7_cleanup() { local _d; for _d in "${O7_TMPDIRS[@]}"; do [ -n "$_d" ] && rm -rf "$_d"; done; }
trap o7_cleanup EXIT
fail=0
check() {
  local desc="$1" result="$2"
  if [ "$result" -eq 0 ]; then
    echo "PASS: $desc"
    pass=$((pass + 1))
  else
    echo "FAIL: $desc"
    fail=$((fail + 1))
  fi
}

RETAINED_JSON=tests/data/retained_terraform_output.json
EMPTY_JSON=tests/data/retained_empty_terraform_output.json
PLAIN_JSON=tests/data/sample_terraform_output.json
NOEXPL_JSON=tests/data/retained_noexplicit_terraform_output.json
SCALAR_JSON=tests/data/retained_scalar_terraform_output.json
SCALAR_EXPL_JSON=tests/data/retained_scalar_explicit_terraform_output.json
INVERTED_JSON=tests/data/retained_inverted_terraform_output.json
FALSE_JSON=tests/data/retained_false_terraform_output.json
NULL_JSON=tests/data/retained_null_terraform_output.json
NESTED_JSON=tests/data/retained_nested_terraform_output.json
MULTI_JSON=tests/data/retained_multi_explicit_terraform_output.json

OUT_RETAINED="$(bash scripts/report.sh "$RETAINED_JSON" 2>&1)"; RC_RETAINED=$?
OUT_EMPTY="$(bash scripts/report.sh "$EMPTY_JSON" 2>&1)"; RC_EMPTY=$?
OUT_PLAIN="$(bash scripts/report.sh "$PLAIN_JSON" 2>&1)"; RC_PLAIN=$?
OUT_NOEXPL="$(bash scripts/report.sh "$NOEXPL_JSON" 2>&1)"; RC_NOEXPL=$?
OUT_SCALAR="$(bash scripts/report.sh "$SCALAR_JSON" 2>&1)"; RC_SCALAR=$?
OUT_SCALAR_EXPL="$(bash scripts/report.sh "$SCALAR_EXPL_JSON" 2>&1)"; RC_SCALAR_EXPL=$?
OUT_INVERTED="$(bash scripts/report.sh "$INVERTED_JSON" 2>&1)"; RC_INVERTED=$?
OUT_FALSE="$(bash scripts/report.sh "$FALSE_JSON" 2>&1)"; RC_FALSE=$?
OUT_NULL="$(bash scripts/report.sh "$NULL_JSON" 2>&1)"; RC_NULL=$?
OUT_NESTED="$(bash scripts/report.sh "$NESTED_JSON" 2>&1)"; RC_NESTED=$?
OUT_MULTI="$(bash scripts/report.sh "$MULTI_JSON" 2>&1)"; RC_MULTI=$?

# ---------------------------------------------------------------------------
# STRIP THE JSON PASS-THROUGH BEFORE GREPPING. THIS IS NOT COSMETIC.
# report.sh emits the input JSON verbatim first (D-03), and that JSON CONTAINS
# the strings "bastion", "egress", "retained_resources" and
# "retained_resources_explicit". A naive `grep bastion <whole output>` therefore
# matches the ECHOED INPUT and passes no matter what the new section does --
# four assertions in the first draft of this suite were vacuous exactly that
# way and could not fail. (Same defect bg.sh's own selftest records against
# its "=== bg.sh CMD ===" header line.)
#
# `jq '.'` closes the object with a `}` alone on a line at column 0, so
# everything AFTER that line is the rendered report. Anchored on `^\}$` rather
# than on a blank line, because the table contains blank lines too.
after_json() { printf '%s\n' "$1" | awk 'f { print } /^\}$/ { f = 1 }'; }
json_only()  { printf '%s\n' "$1" | awk '{ print } /^\}$/ { exit }'; }

SEC_RETAINED="$(after_json "$OUT_RETAINED")"
SEC_EMPTY="$(after_json "$OUT_EMPTY")"
SEC_PLAIN="$(after_json "$OUT_PLAIN")"

# ---------------------------------------------------------------------------
# AND NOW NARROW AGAIN, TO THE RETAINED SECTION ITSELF. SECOND VACUOUS ROUND.
# Stripping the JSON was not enough: the TABLE renders every output as a row,
# so it already contains a literal `retained_resources  ["bastion","egress"]`.
# `grep -i RETAINED` matched that row, `grep bastion` matched its value and
# `grep -i explicit` matched the `retained_resources_explicit` row -- so CASE 1
# and CASE 5 passed against an unmodified report.sh. That generic blob is
# PRECISELY what this item exists to replace: "the data is technically present"
# is not "surfaced".
#
# The discriminator is CASE. The table prints the output NAME in lowercase at
# line start (`retained_resources`); the section header is uppercase
# (`RETAINED RESOURCES`). A case-SENSITIVE anchored match tells them apart, and
# a mutation that deletes the section while leaving the table cannot pass.
retained_section() { printf '%s\n' "$1" | awk '/^RETAINED RESOURCES/ { f = 1 } f { print }'; }

BLOCK_RETAINED="$(retained_section "$SEC_RETAINED")"
BLOCK_EMPTY="$(retained_section "$SEC_EMPTY")"
BLOCK_PLAIN="$(retained_section "$SEC_PLAIN")"
BLOCK_NOEXPL="$(retained_section "$(after_json "$OUT_NOEXPL")")"
BLOCK_SCALAR="$(retained_section "$(after_json "$OUT_SCALAR")")"
BLOCK_SCALAR_EXPL="$(retained_section "$(after_json "$OUT_SCALAR_EXPL")")"
BLOCK_INVERTED="$(retained_section "$(after_json "$OUT_INVERTED")")"
BLOCK_MULTI="$(retained_section "$(after_json "$OUT_MULTI")")"

# ---------------------------------------------------------------------------
# PATTERN WITNESSES AND THEIR ABLATION CONTROLS -- R-66.
#
# Every assertion this block serves is an ABSENCE assertion: `grep ... ; [ $? -ne 0 ]`,
# asserting that report.sh does NOT emit some string. Each one already has its
# subject pinned by a POSITIVE on the same captured output a line or two away,
# so a crash, an empty capture or a refusal reddens the positive rather than
# passing the absence. Four of the five ways an assertion can be vacuous are
# therefore already closed at every one of these sites.
#
# THE FIFTH IS NOT, and nothing in this suite closed it: a TYPO IN THE PATTERN
# ITSELF. Misspell `Permission denied` and the assertion passes forever, against
# every input, including one that really does leak it. No positive can close
# that route here, because a positive would mean asserting that report.sh DOES
# leak bash internals -- the bug the suite exists to forbid.
#
# So each pattern is BOUND ONCE below and read by its assertion through that
# binding, and the SAME bound pattern is asserted to still match a hand-written
# sample. For an ALTERNATION that takes ONE SAMPLE PER BRANCH -- a single sample
# witnesses whichever branch it happens to hit and leaves the rest free to rot.
#
# AND PER-BRANCH ONLY MEANS SOMETHING IF EACH SAMPLE EXERCISES ONE BRANCH, so
# every multi-branch witness is paired with an ABLATION CONTROL: the same sample
# against the same pattern with that one branch REMOVED, asserted NOT to match.
# Without it a sample that quietly matches two branches witnesses neither.
# ---------------------------------------------------------------------------
echo "R-66: pattern witnesses -- every forbidden string this suite names, proven still matched"

# DROP ONE ALTERNATIVE FROM AN ERE, DERIVED -- NOT HAND-WRITTEN. Round-1 review
# finding 1: the ablation controls below used to carry a hand-written copy of
# the parent pattern with one branch removed, and NOTHING tied the copy to the
# parent. Measured: setting `P_PERM_LEAK_NO1='ZZZNEVERMATCHES'` AND overlapping
# `SAMPLE_PERM_DENIED` so it matched two branches left this suite at 440 passed,
# 0 failed -- the control that exists to catch exactly that overlap had been
# disarmed by corrupting its own pattern. That is the recursive vacuity R-59,
# R-60, R-63 and R-64 each closed one instance of, re-introduced inside the fix
# for it. Deriving the ablation from `$P_X` removes the copy, so it cannot drift.
# `read -r -a` is used rather than word-splitting because these patterns contain
# `*` and `[`, which globbing would eat.
o7_drop_alt() {
  local pat="$1" n="$2" i out=""
  local -a parts
  IFS='|' read -r -a parts <<< "$pat"
  for ((i = 0; i < ${#parts[@]}; i++)); do
    [ "$((i + 1))" -eq "$n" ] && continue
    [ -n "$out" ] && out="$out|"
    out="$out${parts[i]}"
  done
  printf '%s' "$out"
}
# SELF-PROOF of the helper, on hand-checked literals. A broken o7_drop_alt would
# make every control below vacuous at once -- the same recursion one level up --
# so it is proven by EQUALITY, which cannot pass against a derived-nothing run.
[ "$(o7_drop_alt 'a|b|c' 2)" = "a|c" ]
check "SELF-PROOF: o7_drop_alt removes the middle alternative" $?
[ "$(o7_drop_alt 'a|b|c' 1)" = "b|c" ]
check "SELF-PROOF: ...and the first" $?
[ "$(o7_drop_alt 'a|b|c' 3)" = "a|b" ]
check "SELF-PROOF: ...and the last" $?
[ "$(o7_drop_alt 'solo' 1)" = "" ]
check "SELF-PROOF: ...and dropping the only alternative leaves nothing" $?


SAMPLE_ABSENT_ROW='  absent  explicit'
SAMPLE_BASH_LINENO='scripts/report.sh: line 102: oops'
SAMPLE_BASTION_ROW='  bastion  explicit'
SAMPLE_COULD_NOT_OPEN='x.json: could not be opened'
SAMPLE_COULD_NOT_READ='x.json: could not be read'
SAMPLE_GARBLED_JSON='the document is a not JSON document'
SAMPLE_IMPLIED_LABEL='implied'
SAMPLE_IS_A_DIRECTORY='/tmp: is a directory, not a JSON document'
SAMPLE_JSON_SENSITIVE='  "sensitive": false,'
SAMPLE_LEFT_RUNNING='the levels are left running in Azure'
SAMPLE_MISSING_UNREADABLE='x.json: is missing or not readable'
SAMPLE_NO_SUCH_DEVICE='report.sh: No such device'
SAMPLE_NO_SUCH_FILE='/nonexistent/x.json: No such file or directory'
SAMPLE_PERM_DENIED='/x/noperm.json: Permission denied'
SAMPLE_RC_ZERO='RC=0'
SAMPLE_READS_CONFIG='reads the CONFIG, not Azure'
SAMPLE_READ_ERROR='bash: read error'
SAMPLE_RETAIN_NOSEP='run task retain --dry-run to preview'
SAMPLE_STATED_DEPLOYED='  bastion  STATED DEPLOYED'
SAMPLE_STDIN_CLOSED='report: stdin is closed'
SAMPLE_STILL_RUNNING='the levels are still running in Azure'
SAMPLE_UNBOUND_VAR='bash: VAR: unbound variable'
SAMPLE_UNEXPECTED_SHAPE='RETAINED (unexpected shape)'
SAMPLE_WRONLY_FD='stdin: not readable (opened write-only?)'

P_JSON_SENSITIVE='"sensitive"'
grep -q "$P_JSON_SENSITIVE" <<< "$SAMPLE_JSON_SENSITIVE"
check "WITNESS: P_JSON_SENSITIVE still matches the string it forbids (SAMPLE_JSON_SENSITIVE)" $?

P_SOCK_ARG_LEAK='No such device|line [0-9]+:|read error'
grep -qE "$P_SOCK_ARG_LEAK" <<< "$SAMPLE_NO_SUCH_DEVICE"
check "WITNESS: P_SOCK_ARG_LEAK still matches the string it forbids (SAMPLE_NO_SUCH_DEVICE)" $?
_O7_ABL="$(o7_drop_alt "$P_SOCK_ARG_LEAK" 1)"
grep -qE "$_O7_ABL" <<< "$SAMPLE_NO_SUCH_DEVICE"
[ $? -ne 0 ]
check "CONTROL: SAMPLE_NO_SUCH_DEVICE exercises alternative 1 of P_SOCK_ARG_LEAK ALONE" $?
grep -qE "$P_SOCK_ARG_LEAK" <<< "$SAMPLE_BASH_LINENO"
check "WITNESS: P_SOCK_ARG_LEAK still matches the string it forbids (SAMPLE_BASH_LINENO)" $?
_O7_ABL="$(o7_drop_alt "$P_SOCK_ARG_LEAK" 2)"
grep -qE "$_O7_ABL" <<< "$SAMPLE_BASH_LINENO"
[ $? -ne 0 ]
check "CONTROL: SAMPLE_BASH_LINENO exercises alternative 2 of P_SOCK_ARG_LEAK ALONE" $?
grep -qE "$P_SOCK_ARG_LEAK" <<< "$SAMPLE_READ_ERROR"
check "WITNESS: P_SOCK_ARG_LEAK still matches the string it forbids (SAMPLE_READ_ERROR)" $?
_O7_ABL="$(o7_drop_alt "$P_SOCK_ARG_LEAK" 3)"
grep -qE "$_O7_ABL" <<< "$SAMPLE_READ_ERROR"
[ $? -ne 0 ]
check "CONTROL: SAMPLE_READ_ERROR exercises alternative 3 of P_SOCK_ARG_LEAK ALONE" $?

P_MISS_LEAK='No such file|read error|line [0-9]+:'
grep -qE "$P_MISS_LEAK" <<< "$SAMPLE_NO_SUCH_FILE"
check "WITNESS: P_MISS_LEAK still matches the string it forbids (SAMPLE_NO_SUCH_FILE)" $?
_O7_ABL="$(o7_drop_alt "$P_MISS_LEAK" 1)"
grep -qE "$_O7_ABL" <<< "$SAMPLE_NO_SUCH_FILE"
[ $? -ne 0 ]
check "CONTROL: SAMPLE_NO_SUCH_FILE exercises alternative 1 of P_MISS_LEAK ALONE" $?
grep -qE "$P_MISS_LEAK" <<< "$SAMPLE_READ_ERROR"
check "WITNESS: P_MISS_LEAK still matches the string it forbids (SAMPLE_READ_ERROR)" $?
_O7_ABL="$(o7_drop_alt "$P_MISS_LEAK" 2)"
grep -qE "$_O7_ABL" <<< "$SAMPLE_READ_ERROR"
[ $? -ne 0 ]
check "CONTROL: SAMPLE_READ_ERROR exercises alternative 2 of P_MISS_LEAK ALONE" $?
grep -qE "$P_MISS_LEAK" <<< "$SAMPLE_BASH_LINENO"
check "WITNESS: P_MISS_LEAK still matches the string it forbids (SAMPLE_BASH_LINENO)" $?
_O7_ABL="$(o7_drop_alt "$P_MISS_LEAK" 3)"
grep -qE "$_O7_ABL" <<< "$SAMPLE_BASH_LINENO"
[ $? -ne 0 ]
check "CONTROL: SAMPLE_BASH_LINENO exercises alternative 3 of P_MISS_LEAK ALONE" $?

P_PERM_LEAK='Permission denied|read error|line [0-9]+:'
grep -qE "$P_PERM_LEAK" <<< "$SAMPLE_PERM_DENIED"
check "WITNESS: P_PERM_LEAK still matches the string it forbids (SAMPLE_PERM_DENIED)" $?
_O7_ABL="$(o7_drop_alt "$P_PERM_LEAK" 1)"
grep -qE "$_O7_ABL" <<< "$SAMPLE_PERM_DENIED"
[ $? -ne 0 ]
check "CONTROL: SAMPLE_PERM_DENIED exercises alternative 1 of P_PERM_LEAK ALONE" $?
grep -qE "$P_PERM_LEAK" <<< "$SAMPLE_READ_ERROR"
check "WITNESS: P_PERM_LEAK still matches the string it forbids (SAMPLE_READ_ERROR)" $?
_O7_ABL="$(o7_drop_alt "$P_PERM_LEAK" 2)"
grep -qE "$_O7_ABL" <<< "$SAMPLE_READ_ERROR"
[ $? -ne 0 ]
check "CONTROL: SAMPLE_READ_ERROR exercises alternative 2 of P_PERM_LEAK ALONE" $?
grep -qE "$P_PERM_LEAK" <<< "$SAMPLE_BASH_LINENO"
check "WITNESS: P_PERM_LEAK still matches the string it forbids (SAMPLE_BASH_LINENO)" $?
_O7_ABL="$(o7_drop_alt "$P_PERM_LEAK" 3)"
grep -qE "$_O7_ABL" <<< "$SAMPLE_BASH_LINENO"
[ $? -ne 0 ]
check "CONTROL: SAMPLE_BASH_LINENO exercises alternative 3 of P_PERM_LEAK ALONE" $?

P_UNEXPECTED_SHAPE='RETAINED (unexpected shape)'
grep -q "$P_UNEXPECTED_SHAPE" <<< "$SAMPLE_UNEXPECTED_SHAPE"
check "WITNESS: P_UNEXPECTED_SHAPE still matches the string it forbids (SAMPLE_UNEXPECTED_SHAPE)" $?

P_STATED_DEPLOYED='STATED DEPLOYED'
grep -q "$P_STATED_DEPLOYED" <<< "$SAMPLE_STATED_DEPLOYED"
check "WITNESS: P_STATED_DEPLOYED still matches the string it forbids (SAMPLE_STATED_DEPLOYED)" $?

P_ABSENT_ROW='^ *absent '
grep -qE "$P_ABSENT_ROW" <<< "$SAMPLE_ABSENT_ROW"
check "WITNESS: P_ABSENT_ROW still matches the string it forbids (SAMPLE_ABSENT_ROW)" $?

P_BASTION_ANY='^ *bastion'
grep -qE "$P_BASTION_ANY" <<< "$SAMPLE_BASTION_ROW"
check "WITNESS: P_BASTION_ANY still matches the string it forbids (SAMPLE_BASTION_ROW)" $?

P_BASTION_ROW='^ *bastion '
grep -qE "$P_BASTION_ROW" <<< "$SAMPLE_BASTION_ROW"
check "WITNESS: P_BASTION_ROW still matches the string it forbids (SAMPLE_BASTION_ROW)" $?

P_RC_ZERO='^RC=0'
grep -q "$P_RC_ZERO" <<< "$SAMPLE_RC_ZERO"
check "WITNESS: P_RC_ZERO still matches the string it forbids (SAMPLE_RC_ZERO)" $?

P_EMPTYFILE_LEAK='could not be read|read error|line [0-9]+:'
grep -qE "$P_EMPTYFILE_LEAK" <<< "$SAMPLE_COULD_NOT_READ"
check "WITNESS: P_EMPTYFILE_LEAK still matches the string it forbids (SAMPLE_COULD_NOT_READ)" $?
_O7_ABL="$(o7_drop_alt "$P_EMPTYFILE_LEAK" 1)"
grep -qE "$_O7_ABL" <<< "$SAMPLE_COULD_NOT_READ"
[ $? -ne 0 ]
check "CONTROL: SAMPLE_COULD_NOT_READ exercises alternative 1 of P_EMPTYFILE_LEAK ALONE" $?
grep -qE "$P_EMPTYFILE_LEAK" <<< "$SAMPLE_READ_ERROR"
check "WITNESS: P_EMPTYFILE_LEAK still matches the string it forbids (SAMPLE_READ_ERROR)" $?
_O7_ABL="$(o7_drop_alt "$P_EMPTYFILE_LEAK" 2)"
grep -qE "$_O7_ABL" <<< "$SAMPLE_READ_ERROR"
[ $? -ne 0 ]
check "CONTROL: SAMPLE_READ_ERROR exercises alternative 2 of P_EMPTYFILE_LEAK ALONE" $?
grep -qE "$P_EMPTYFILE_LEAK" <<< "$SAMPLE_BASH_LINENO"
check "WITNESS: P_EMPTYFILE_LEAK still matches the string it forbids (SAMPLE_BASH_LINENO)" $?
_O7_ABL="$(o7_drop_alt "$P_EMPTYFILE_LEAK" 3)"
grep -qE "$_O7_ABL" <<< "$SAMPLE_BASH_LINENO"
[ $? -ne 0 ]
check "CONTROL: SAMPLE_BASH_LINENO exercises alternative 3 of P_EMPTYFILE_LEAK ALONE" $?

P_IMPLIED_LABEL='implied'
grep -qx "$P_IMPLIED_LABEL" <<< "$SAMPLE_IMPLIED_LABEL"
check "WITNESS: P_IMPLIED_LABEL still matches the string it forbids (SAMPLE_IMPLIED_LABEL)" $?

P_PATH_GUARD='is a directory|could not be read|could not be opened|is missing or not readable'
grep -qE "$P_PATH_GUARD" <<< "$SAMPLE_IS_A_DIRECTORY"
check "WITNESS: P_PATH_GUARD still matches the string it forbids (SAMPLE_IS_A_DIRECTORY)" $?
_O7_ABL="$(o7_drop_alt "$P_PATH_GUARD" 1)"
grep -qE "$_O7_ABL" <<< "$SAMPLE_IS_A_DIRECTORY"
[ $? -ne 0 ]
check "CONTROL: SAMPLE_IS_A_DIRECTORY exercises alternative 1 of P_PATH_GUARD ALONE" $?
grep -qE "$P_PATH_GUARD" <<< "$SAMPLE_COULD_NOT_READ"
check "WITNESS: P_PATH_GUARD still matches the string it forbids (SAMPLE_COULD_NOT_READ)" $?
_O7_ABL="$(o7_drop_alt "$P_PATH_GUARD" 2)"
grep -qE "$_O7_ABL" <<< "$SAMPLE_COULD_NOT_READ"
[ $? -ne 0 ]
check "CONTROL: SAMPLE_COULD_NOT_READ exercises alternative 2 of P_PATH_GUARD ALONE" $?
grep -qE "$P_PATH_GUARD" <<< "$SAMPLE_COULD_NOT_OPEN"
check "WITNESS: P_PATH_GUARD still matches the string it forbids (SAMPLE_COULD_NOT_OPEN)" $?
_O7_ABL="$(o7_drop_alt "$P_PATH_GUARD" 3)"
grep -qE "$_O7_ABL" <<< "$SAMPLE_COULD_NOT_OPEN"
[ $? -ne 0 ]
check "CONTROL: SAMPLE_COULD_NOT_OPEN exercises alternative 3 of P_PATH_GUARD ALONE" $?
grep -qE "$P_PATH_GUARD" <<< "$SAMPLE_MISSING_UNREADABLE"
check "WITNESS: P_PATH_GUARD still matches the string it forbids (SAMPLE_MISSING_UNREADABLE)" $?
_O7_ABL="$(o7_drop_alt "$P_PATH_GUARD" 4)"
grep -qE "$_O7_ABL" <<< "$SAMPLE_MISSING_UNREADABLE"
[ $? -ne 0 ]
check "CONTROL: SAMPLE_MISSING_UNREADABLE exercises alternative 4 of P_PATH_GUARD ALONE" $?

P_GARBLED_JSON='is a not JSON'
grep -q "$P_GARBLED_JSON" <<< "$SAMPLE_GARBLED_JSON"
check "WITNESS: P_GARBLED_JSON still matches the string it forbids (SAMPLE_GARBLED_JSON)" $?

P_LEFT_RUNNING='left running in Azure'
grep -qi "$P_LEFT_RUNNING" <<< "$SAMPLE_LEFT_RUNNING"
check "WITNESS: P_LEFT_RUNNING still matches the string it forbids (SAMPLE_LEFT_RUNNING)" $?

P_EMPTYARG_LEAK='line [0-9]+:|unbound variable|read error'
grep -qE "$P_EMPTYARG_LEAK" <<< "$SAMPLE_BASH_LINENO"
check "WITNESS: P_EMPTYARG_LEAK still matches the string it forbids (SAMPLE_BASH_LINENO)" $?
_O7_ABL="$(o7_drop_alt "$P_EMPTYARG_LEAK" 1)"
grep -qE "$_O7_ABL" <<< "$SAMPLE_BASH_LINENO"
[ $? -ne 0 ]
check "CONTROL: SAMPLE_BASH_LINENO exercises alternative 1 of P_EMPTYARG_LEAK ALONE" $?
grep -qE "$P_EMPTYARG_LEAK" <<< "$SAMPLE_UNBOUND_VAR"
check "WITNESS: P_EMPTYARG_LEAK still matches the string it forbids (SAMPLE_UNBOUND_VAR)" $?
_O7_ABL="$(o7_drop_alt "$P_EMPTYARG_LEAK" 2)"
grep -qE "$_O7_ABL" <<< "$SAMPLE_UNBOUND_VAR"
[ $? -ne 0 ]
check "CONTROL: SAMPLE_UNBOUND_VAR exercises alternative 2 of P_EMPTYARG_LEAK ALONE" $?
grep -qE "$P_EMPTYARG_LEAK" <<< "$SAMPLE_READ_ERROR"
check "WITNESS: P_EMPTYARG_LEAK still matches the string it forbids (SAMPLE_READ_ERROR)" $?
_O7_ABL="$(o7_drop_alt "$P_EMPTYARG_LEAK" 3)"
grep -qE "$_O7_ABL" <<< "$SAMPLE_READ_ERROR"
[ $? -ne 0 ]
check "CONTROL: SAMPLE_READ_ERROR exercises alternative 3 of P_EMPTYARG_LEAK ALONE" $?

P_READ_ERROR_BARE='read error'
grep -q "$P_READ_ERROR_BARE" <<< "$SAMPLE_READ_ERROR"
check "WITNESS: P_READ_ERROR_BARE still matches the string it forbids (SAMPLE_READ_ERROR)" $?

P_STDIN_LEAK='read error|line [0-9]+:|unbound variable'
grep -qE "$P_STDIN_LEAK" <<< "$SAMPLE_READ_ERROR"
check "WITNESS: P_STDIN_LEAK still matches the string it forbids (SAMPLE_READ_ERROR)" $?
_O7_ABL="$(o7_drop_alt "$P_STDIN_LEAK" 1)"
grep -qE "$_O7_ABL" <<< "$SAMPLE_READ_ERROR"
[ $? -ne 0 ]
check "CONTROL: SAMPLE_READ_ERROR exercises alternative 1 of P_STDIN_LEAK ALONE" $?
grep -qE "$P_STDIN_LEAK" <<< "$SAMPLE_BASH_LINENO"
check "WITNESS: P_STDIN_LEAK still matches the string it forbids (SAMPLE_BASH_LINENO)" $?
_O7_ABL="$(o7_drop_alt "$P_STDIN_LEAK" 2)"
grep -qE "$_O7_ABL" <<< "$SAMPLE_BASH_LINENO"
[ $? -ne 0 ]
check "CONTROL: SAMPLE_BASH_LINENO exercises alternative 2 of P_STDIN_LEAK ALONE" $?
grep -qE "$P_STDIN_LEAK" <<< "$SAMPLE_UNBOUND_VAR"
check "WITNESS: P_STDIN_LEAK still matches the string it forbids (SAMPLE_UNBOUND_VAR)" $?
_O7_ABL="$(o7_drop_alt "$P_STDIN_LEAK" 3)"
grep -qE "$_O7_ABL" <<< "$SAMPLE_UNBOUND_VAR"
[ $? -ne 0 ]
check "CONTROL: SAMPLE_UNBOUND_VAR exercises alternative 3 of P_STDIN_LEAK ALONE" $?

P_DIRFD_LEAK='read error|unbound variable'
grep -qE "$P_DIRFD_LEAK" <<< "$SAMPLE_READ_ERROR"
check "WITNESS: P_DIRFD_LEAK still matches the string it forbids (SAMPLE_READ_ERROR)" $?
_O7_ABL="$(o7_drop_alt "$P_DIRFD_LEAK" 1)"
grep -qE "$_O7_ABL" <<< "$SAMPLE_READ_ERROR"
[ $? -ne 0 ]
check "CONTROL: SAMPLE_READ_ERROR exercises alternative 1 of P_DIRFD_LEAK ALONE" $?
grep -qE "$P_DIRFD_LEAK" <<< "$SAMPLE_UNBOUND_VAR"
check "WITNESS: P_DIRFD_LEAK still matches the string it forbids (SAMPLE_UNBOUND_VAR)" $?
_O7_ABL="$(o7_drop_alt "$P_DIRFD_LEAK" 2)"
grep -qE "$_O7_ABL" <<< "$SAMPLE_UNBOUND_VAR"
[ $? -ne 0 ]
check "CONTROL: SAMPLE_UNBOUND_VAR exercises alternative 2 of P_DIRFD_LEAK ALONE" $?

P_WRONLY_LEAK='read error|unbound variable|line [0-9]+:'
grep -qE "$P_WRONLY_LEAK" <<< "$SAMPLE_READ_ERROR"
check "WITNESS: P_WRONLY_LEAK still matches the string it forbids (SAMPLE_READ_ERROR)" $?
_O7_ABL="$(o7_drop_alt "$P_WRONLY_LEAK" 1)"
grep -qE "$_O7_ABL" <<< "$SAMPLE_READ_ERROR"
[ $? -ne 0 ]
check "CONTROL: SAMPLE_READ_ERROR exercises alternative 1 of P_WRONLY_LEAK ALONE" $?
grep -qE "$P_WRONLY_LEAK" <<< "$SAMPLE_UNBOUND_VAR"
check "WITNESS: P_WRONLY_LEAK still matches the string it forbids (SAMPLE_UNBOUND_VAR)" $?
_O7_ABL="$(o7_drop_alt "$P_WRONLY_LEAK" 2)"
grep -qE "$_O7_ABL" <<< "$SAMPLE_UNBOUND_VAR"
[ $? -ne 0 ]
check "CONTROL: SAMPLE_UNBOUND_VAR exercises alternative 2 of P_WRONLY_LEAK ALONE" $?
grep -qE "$P_WRONLY_LEAK" <<< "$SAMPLE_BASH_LINENO"
check "WITNESS: P_WRONLY_LEAK still matches the string it forbids (SAMPLE_BASH_LINENO)" $?
_O7_ABL="$(o7_drop_alt "$P_WRONLY_LEAK" 3)"
grep -qE "$_O7_ABL" <<< "$SAMPLE_BASH_LINENO"
[ $? -ne 0 ]
check "CONTROL: SAMPLE_BASH_LINENO exercises alternative 3 of P_WRONLY_LEAK ALONE" $?

P_READS_CONFIG='reads the CONFIG, not Azure'
grep -qF "$P_READS_CONFIG" <<< "$SAMPLE_READS_CONFIG"
check "WITNESS: P_READS_CONFIG still matches the string it forbids (SAMPLE_READS_CONFIG)" $?

P_CLOSED_FD_GUARD='stdin is closed|not readable \(opened write-only'
grep -qE "$P_CLOSED_FD_GUARD" <<< "$SAMPLE_STDIN_CLOSED"
check "WITNESS: P_CLOSED_FD_GUARD still matches the string it forbids (SAMPLE_STDIN_CLOSED)" $?
_O7_ABL="$(o7_drop_alt "$P_CLOSED_FD_GUARD" 1)"
grep -qE "$_O7_ABL" <<< "$SAMPLE_STDIN_CLOSED"
[ $? -ne 0 ]
check "CONTROL: SAMPLE_STDIN_CLOSED exercises alternative 1 of P_CLOSED_FD_GUARD ALONE" $?
grep -qE "$P_CLOSED_FD_GUARD" <<< "$SAMPLE_WRONLY_FD"
check "WITNESS: P_CLOSED_FD_GUARD still matches the string it forbids (SAMPLE_WRONLY_FD)" $?
_O7_ABL="$(o7_drop_alt "$P_CLOSED_FD_GUARD" 2)"
grep -qE "$_O7_ABL" <<< "$SAMPLE_WRONLY_FD"
[ $? -ne 0 ]
check "CONTROL: SAMPLE_WRONLY_FD exercises alternative 2 of P_CLOSED_FD_GUARD ALONE" $?

P_STILL_RUNNING='still running in Azure'
grep -qi "$P_STILL_RUNNING" <<< "$SAMPLE_STILL_RUNNING"
check "WITNESS: P_STILL_RUNNING still matches the string it forbids (SAMPLE_STILL_RUNNING)" $?

P_RETAIN_NOSEP='task retain --dry-run'
grep -qE "$P_RETAIN_NOSEP" <<< "$SAMPLE_RETAIN_NOSEP"
check "WITNESS: P_RETAIN_NOSEP still matches the string it forbids (SAMPLE_RETAIN_NOSEP)" $?

P_WRITE_ONLY_WORD='write-only'
grep -q "$P_WRITE_ONLY_WORD" <<< "$SAMPLE_WRONLY_FD"
check "WITNESS: P_WRITE_ONLY_WORD still matches the string it forbids (SAMPLE_WRONLY_FD)" $?

echo
# Prove the splitter itself works before relying on it -- a splitter that
# returned nothing would make every assertion below vacuous in a NEW way.
grep -q 'opencp-dev-rg' <<< "$SEC_RETAINED"
check "SELF-PROOF: the JSON splitter leaves the rendered report behind" $?
grep -q "$P_JSON_SENSITIVE" <<< "$SEC_RETAINED"
[ $? -ne 0 ]
check "SELF-PROOF: the JSON splitter removed the JSON pass-through" $?
echo

# CASE 1 — a non-empty retained set gets its own named section, distinguished
#          from the generic table row by an UPPERCASE anchored header.
echo "CASE 1: a non-empty retained set gets its own named section"
grep -q '^RETAINED RESOURCES' <<< "$SEC_RETAINED"; check "the report names a RETAINED RESOURCES section (uppercase header, not the lowercase table row)" $?
grep -q 'bastion' <<< "$BLOCK_RETAINED"; check "the SECTION names the retained level 'bastion'" $?
grep -q 'egress' <<< "$BLOCK_RETAINED"; check "the SECTION names the retained level 'egress' (sugar-driven, which the advisory stays silent on)" $?

echo
grep -q . <<< "$BLOCK_RETAINED"
check "SELF-PROOF: the section extractor returned a non-empty block" $?

echo
# CASE 2 — the section states R-8's ACTUAL harm (cost, untracked drift),
#          not merely the fact that something is retained.
echo "CASE 2: the section states R-8's ACTUAL harm, not just the fact"
# R-8: "it then costs money and drifts silently". A list of names that does not
# say WHY it matters is a list the operator scrolls past.
grep -qi 'billing\|cost' <<< "$BLOCK_RETAINED"; check "it says the resources still cost money" $?
grep -qi 'drift\|no longer managed\|not managed' <<< "$BLOCK_RETAINED"; check "it says Terraform no longer tracks them" $?

echo
# CASE 3 — THE REGRESSION GUARD. Nothing retained must print NO section, so
#          the two committed golden files stay byte-identical.
echo "CASE 3: NOTHING retained -> no section at all (the regression guard)"
grep -q '^RETAINED RESOURCES' <<< "$SEC_EMPTY"; [ $? -ne 0 ]; check "an EMPTY retained list prints no section" $?
grep -q '^RETAINED RESOURCES' <<< "$SEC_PLAIN"; [ $? -ne 0 ]; check "output with NO retained_resources key prints no section (back-compat with the committed goldens)" $?

echo
# CASE 4 — the pre-existing report contract (D-03 JSON pass-through, table,
#          exit codes) is untouched by this item.
echo "CASE 4: the existing report contract is untouched"
grep -q 'opencp-dev-rg' <<< "$SEC_RETAINED"; check "ordinary outputs still render" $?
[ "$RC_RETAINED" -eq 0 ]; check "exit 0 on the retained input" $?
[ "$RC_EMPTY" -eq 0 ]; check "exit 0 on the empty-retained input" $?
[ "$RC_PLAIN" -eq 0 ]; check "exit 0 on the plain input" $?
# The JSON section is a verbatim pass-through (D-03). Retaining must not edit it.
json_only "$OUT_RETAINED" | jq -e 'has("retained_resources")' >/dev/null 2>&1
check "the JSON section still parses and carries retained_resources verbatim" $?

echo
# CASE 5 — the report distinguishes the advisory SUBSET (deliberate retains)
#          from the full list, so the two R-8 surfaces cannot look contradictory.
echo "CASE 5: the ADVISORY SUBSET is distinguished from the full list"
# bastion is an explicit retain, egress is sugar-driven. The report lists both,
# but the operator needs to know which one the plan-time advisory will nag
# about -- otherwise the two surfaces appear to disagree.
grep -qi 'deliberate\|explicit' <<< "$BLOCK_RETAINED"; check "the report marks which retains were deliberate" $?

# THE ROW-TO-LABEL MAPPING, NOT MERELY THE PRESENCE OF THE WORDS.
# MEASURED SURVIVING MUTATION (O-07 adversarial review, finding 2): replacing
# report.sh's `grep -qxF "$lvl"` lookup with `if true` labels EVERY retained
# level "deliberate" and left this suite at 16/16, because the assertion above
# greps the whole block for the word. An all-deliberate report tells the
# operator the plan-time advisory warns on a level it is in fact SILENT on --
# the precise contradiction the RETAIN WAS column exists to prevent. These two
# assertions bind each level to ITS OWN label.
# `bastion` is in retained_resources_explicit; `egress` is not.
grep -qE '^ *bastion +deliberate' <<< "$BLOCK_RETAINED"
check "bastion (in the explicit list) is labelled DELIBERATE on its own row" $?
grep -qE '^ *egress +implied' <<< "$BLOCK_RETAINED"
check "egress (NOT in the explicit list) is labelled IMPLIED on its own row" $?

echo
# CASE 6 — the sibling key ABSENT must not be reported as "implied".
#          An older state file applied by a pre-O-07 version carries
#          retained_resources but NOT retained_resources_explicit. Labelling
#          those rows "implied" asserts the advisory is silent on them, which
#          is a FALSE statement rather than a degraded one.
echo "CASE 6: a MISSING retained_resources_explicit is reported as unknown, not as implied"
grep -q . <<< "$BLOCK_NOEXPL"
check "the section still renders when the explicit sibling is absent" $?
grep -qi 'unknown' <<< "$BLOCK_NOEXPL"
check "rows are labelled UNKNOWN when the explicit list cannot be read" $?
# ANCHORED ON THE LABEL COLUMN, NOT THE PROSE. A blunt `grep -qi implied`
# over the block FAILED here against a CORRECT implementation, because the
# unknown label's own wording is "this state predates the explicit/implied
# split". The requirement is that no ROW IS LABELLED implied, not that the word
# never appears -- a false positive in the opposite direction from this file's
# other four, and the same root cause: matching text instead of structure.
# ROUND-1 REVIEW OF R-66, FINDING 4 -- THE ONE SITE WHERE THE "ALREADY PINNED"
# CLAIM WAS FALSE. The subject here is not a captured output but a DERIVED
# extraction, and the positives nearby pin `$BLOCK_NOEXPL`, not the awk's result.
# Measured: neutering the awk program to `/^ZZZNOMATCH/` left both of these
# assertions GREEN -- the derived-nothing route, wide open, in the two sites
# the triage had counted as covered. The extraction is now bound and proven
# non-empty before it is read.
LABELS_NOEXPL="$(awk '/^ *(bastion|egress) /{print $2}' <<< "$BLOCK_NOEXPL")"
[ -n "$LABELS_NOEXPL" ]
check "SELF-PROOF: the label extraction for NOEXPL derives at least one row" $?
grep -qx "$P_IMPLIED_LABEL" <<< "$LABELS_NOEXPL"
[ $? -ne 0 ]
check "and no ROW IS LABELLED implied (which would claim the advisory is silent on them)" $?
[ "$RC_NOEXPL" -eq 0 ]; check "exit 0 with the sibling absent" $?

echo
# CASE 7 — an UNEXPECTED SHAPE must be loud, never silent. R-8's whole point is
#          that retained resources are invisible; a surface that silently omits
#          itself when the data is malformed re-creates the exact failure.
echo "CASE 7: a non-list retained_resources is reported LOUDLY, not silently dropped"
# ANCHORED, BECAUSE THE UNANCHORED FORM WAS VACUOUS -- AGAIN. The first version
# grepped `after_json` for `RETAINED|unexpected` case-insensitively, which
# matched the generic TABLE ROW `retained_resources  bastion  false` and passed
# against a report.sh that silently dropped the section. That is the FOURTH
# vacuous-assertion round in this file, all the same shape: the data appears
# somewhere in the output, so any loose grep finds it. Match the uppercase
# section header or an explicit marker line, never the row.
grep -qE '^RETAINED RESOURCES|^RETAINED \(unexpected' <<< "$(after_json "$OUT_SCALAR")"
check "a scalar retained_resources still produces a SECTION (fail LOUD, not silent)" $?
# AND THE COMMAND IT SUGGESTS MUST ACTUALLY RUN. Re-review finding 3: this
# branch printed `task retain --dry-run`, which makes go-task print its usage
# banner and exit without running the task -- the ONE actionable instruction in
# a branch the operator only reaches when already confused. go-task needs `--`
# to pass a flag through. The guide had it right; this did not.
grep -qF 'task retain -- --dry-run' <<< "$(after_json "$OUT_SCALAR")"
check "the recovery hint uses the RUNNABLE form (task retain -- --dry-run)" $?
grep -qE "$P_RETAIN_NOSEP" <<< "$(after_json "$OUT_SCALAR")"
[ $? -ne 0 ]
check "and never the non-runnable form (task retain --dry-run)" $?
[ "$RC_SCALAR" -eq 0 ]; check "exit 0 on the malformed-shape input" $?

echo
# CASE 8 — SELF-PROOF for CASE 5. If report.sh labelled every row the same way,
#          CASE 5's two assertions must not BOTH be satisfiable. Proven by
#          construction: they require two DIFFERENT labels on two named rows.
echo "CASE 8: SELF-PROOF that CASE 5 cannot pass on an all-one-label report"
LBLS="$(printf '%s' "$BLOCK_RETAINED" | awk '/^ *(bastion|egress) /{print $2}' | sort -u | wc -l)"
[ "$LBLS" -eq 2 ]
check "the two rows carry two DISTINCT labels (got $LBLS distinct)" $?

echo
# CASE 9 — THE SIBLING GETS THE SAME SHAPE CHECK AS THE PRIMARY.
#          O-07 re-review finding 2: the shape guard was applied to
#          `retained_resources` and NOT to `retained_resources_explicit` one
#          line below, so a scalar sibling produced an empty list with
#          HAVE_EXPLICIT=1 and labelled EVERY row "implied (... the advisory
#          stays SILENT on this)" at exit 0 -- the exact false statement CASE 6
#          exists to prevent, re-armed by fixing the instance instead of the
#          CLASS. Both reads now go through one shape-checking helper.
echo "CASE 9: a MALFORMED retained_resources_explicit falls back to unknown, not implied"
grep -q . <<< "$BLOCK_SCALAR_EXPL"
check "the section still renders when the explicit sibling is a scalar" $?
# ROUND-1 REVIEW OF R-66, FINDING 4 -- THE ONE SITE WHERE THE "ALREADY PINNED"
# CLAIM WAS FALSE. The subject here is not a captured output but a DERIVED
# extraction, and the positives nearby pin `$BLOCK_SCALAR_EXPL`, not the awk's result.
# Measured: neutering the awk program to `/^ZZZNOMATCH/` left both of these
# assertions GREEN -- the derived-nothing route, wide open, in the two sites
# the triage had counted as covered. The extraction is now bound and proven
# non-empty before it is read.
LABELS_SCALAR_EXPL="$(awk '/^ *(bastion|egress) /{print $2}' <<< "$BLOCK_SCALAR_EXPL")"
[ -n "$LABELS_SCALAR_EXPL" ]
check "SELF-PROOF: the label extraction for SCALAR_EXPL derives at least one row" $?
grep -qx "$P_IMPLIED_LABEL" <<< "$LABELS_SCALAR_EXPL"
[ $? -ne 0 ]
check "no row is labelled implied on a malformed explicit sibling" $?
grep -qi 'unknown' <<< "$BLOCK_SCALAR_EXPL"
check "rows fall back to UNKNOWN on a malformed explicit sibling" $?
[ "$RC_SCALAR_EXPL" -eq 0 ]; check "exit 0 on a malformed explicit sibling" $?

echo
# CASE 10 — THE LABEL MUST BE DERIVED FROM THE EXPLICIT LIST, NOT FROM THE
#           LEVEL NAME. THE FIXTURE IS THE TEST.
#           ROUND-3 REVIEW, FINDING 1 (the only `high`). CASE 5 anchors each
#           level to its own label, but every assertion in this file reached
#           report.sh's mapping through ONE fixture, in which `bastion` is the
#           explicit retain and `egress` is not. So a report.sh that ignored
#           the data entirely and hardcoded `[ "$lvl" = "bastion" ]` scored
#           31/31 -- MEASURED by the reviewer, not hypothesised. That is the
#           SIXTH vacuous-assertion round in this file and the same root cause
#           as the other five: one fixture cannot distinguish "derived from the
#           input" from "happens to match this input".
#           CLAUDE.md states the rule this broke: "Fixture distinctness is
#           per-axis... distinct from EVERY fixture that reaches the same code
#           path", not merely distinct from valid.yaml.
#           This fixture INVERTS the axis -- egress explicit, bastion not --
#           so a name-keyed implementation gets both rows backwards.
echo "CASE 10: the deliberate/implied label is derived from the explicit list, not the level name"
grep -qE '^ *egress +deliberate' <<< "$BLOCK_INVERTED"
check "egress is DELIBERATE when IT is the one in the explicit list" $?
grep -qE '^ *bastion +implied' <<< "$BLOCK_INVERTED"
check "bastion is IMPLIED when it is NOT in the explicit list" $?
[ "$RC_INVERTED" -eq 0 ]; check "exit 0 on the inverted fixture" $?

# SELF-PROOF, AND THIS ONE IS THE ACTUAL MUTANT-KILLER. The two assertions
# above could still be satisfied by a second hardcoding. What cannot be faked
# is that THE SAME LEVEL NAME carries OPPOSITE labels across the two fixtures:
# any implementation keyed on the name must give `bastion` the same label in
# both, so this comparison fails for it by construction.
BAS_BASE="$(printf '%s' "$BLOCK_RETAINED"  | awk '/^ *bastion /{print $2}')"
BAS_INV="$( printf '%s' "$BLOCK_INVERTED" | awk '/^ *bastion /{print $2}')"
[ -n "$BAS_BASE" ] && [ -n "$BAS_INV" ] && [ "$BAS_BASE" != "$BAS_INV" ]
check "SELF-PROOF: bastion's label FLIPS between the two fixtures (got '$BAS_BASE' then '$BAS_INV')" $?

echo
# CASE 11 — `false` AND `null` MUST BE LOUD. ROUND-3 REVIEW, FINDING 3.
#           The shape guard read `(.[$k].value // empty) | type`, and jq's `//`
#           treats BOTH `false` and `null` as absent. So a state carrying
#           `retained_resources: false` printed NO section and NO banner, at
#           exit 0 -- indistinguishable from "nothing was retained" while the
#           data said otherwise. The guard built to close the fail-silent class
#           re-armed it for two specific values, on the one surface R-8 exists
#           to guarantee. Now keyed on `has()`, so only a genuinely ABSENT key
#           is silent.
echo "CASE 11: false, null and a nested array are reported LOUDLY, not swallowed"
for pair in "FALSE:boolean" "NULL:null" "NESTED:array-of-nonstring"; do
  var="OUT_${pair%%:*}"; want="${pair#*:}"
  grep -qE "^RETAINED \(unexpected shape\)" <<< "$(after_json "${!var}")"
  check "a ${want} retained_resources produces the LOUD banner" $?
  grep -qF "has type ${want}" <<< "$(after_json "${!var}")"
  check "and the banner NAMES the type it actually got (${want})" $?
done
[ "$RC_FALSE" -eq 0 ] && [ "$RC_NULL" -eq 0 ] && [ "$RC_NESTED" -eq 0 ]
check "exit 0 on all three malformed shapes" $?

echo
# CASE 12 — "UNKNOWN" MUST NOT GUESS WHY. ROUND-3 REVIEW, FINDING 2.
#           A present-but-malformed sibling printed "this state predates the
#           explicit/implied split", which is a FALSE DIAGNOSIS: the key is
#           right there, it is the wrong type. CASE 9's `grep -qi unknown`
#           cannot see the difference -- the loose-grep shape this file keeps
#           apologising for. These assertions bind each CAUSE to its own text
#           and require the two to differ.
echo "CASE 12: the unknown label names the ACTUAL cause (absent vs malformed)"
grep -qF 'predates the explicit/implied split' <<< "$BLOCK_NOEXPL"
check "an ABSENT sibling is explained as predating the split" $?
grep -qF 'has type string, expected a list of strings' <<< "$BLOCK_SCALAR_EXPL"
check "a MALFORMED sibling is explained as a wrong TYPE, not as predating anything" $?
grep -qF 'predates the explicit/implied split' <<< "$BLOCK_SCALAR_EXPL"
[ $? -ne 0 ]
check "and a malformed sibling is NEVER explained as predating the split" $?
# AND IT GETS THE SAME LOUD BANNER THE PRIMARY KEY GETS. The round-2 fix
# claimed "ONE HELPER, BOTH READS" closed this class; the banner was still
# primary-only, so a malformed sibling degraded every row in silence.
grep -qE '^RETAINED \(unexpected shape\) — `retained_resources_explicit`' <<< "$(after_json "$OUT_SCALAR_EXPL")"
check "a malformed sibling raises the banner under ITS OWN key name" $?

echo
# CASE 13 — THE MEMBERSHIP TEST MUST SEARCH THE WHOLE EXPLICIT LIST, NOT ITS
#           FIRST ELEMENT. ROUND-4 REVIEW, FINDING 4.
#           CASE 10 closed "keyed on the level name" but NOT "keyed on the
#           first entry": every fixture reaching this path had an explicit list
#           of length ONE (`["bastion"]`, then `["egress"]`), so replacing the
#           membership test with `[ "$lvl" = <first element> ]` left the suite
#           at 46/46 -- MEASURED by the reviewer. CASE 10's flip self-proof
#           cannot see it either, because first-element equality flips too.
#           That is the SEVENTH vacuous round in this file and, notably, a
#           SECOND instance of the same root cause CASE 10 was added to fix:
#           one fixture per axis is not distinctness on that axis.
#           This fixture makes the matched row the SECOND explicit entry.
echo "CASE 13: membership searches the whole explicit list, not just its first entry"
grep -qE '^ *aks +deliberate' <<< "$BLOCK_MULTI"
check "aks (FIRST in the explicit list) is deliberate" $?
grep -qE '^ *bastion +deliberate' <<< "$BLOCK_MULTI"
check "bastion (SECOND in the explicit list) is ALSO deliberate -- a first-element test fails here" $?
grep -qE '^ *egress +implied' <<< "$BLOCK_MULTI"
check "egress (absent from a MULTI-entry explicit list) is still implied" $?
[ "$RC_MULTI" -eq 0 ]; check "exit 0 on the multi-explicit fixture" $?
# SELF-PROOF: the explicit list really does have more than one entry, so the
# assertion above is testing what its name says. Without this, shrinking the
# fixture to one entry would silently restore the gap.
NEXPL="$(jq -r '.retained_resources_explicit.value | length' tests/data/retained_multi_explicit_terraform_output.json 2>/dev/null)"
[ "${NEXPL:-0}" -ge 2 ]
check "SELF-PROOF: the fixture's explicit list has >=2 entries (got ${NEXPL:-0})" $?

echo
# CASE 14 — THE RETAINED SECTION MUST NEED NOTHING BEYOND WHAT output.sh
#           PREFLIGHTS. ROUND-5 REVIEW, FINDING 1.
#           scripts/output.sh:112 preflights `jq column` and nothing else, so
#           any other external report.sh reaches for is an UNGUARDED runtime
#           dependency: it dies mid-format, after the header and the prose have
#           already printed, with the level list -- R-8's whole point -- simply
#           absent. Round 4 closed exactly this defect for `tail`/`grep`, and
#           the fix comment claimed the externals were "removed entirely"; a
#           `sed` indent survived in the RETAINED branch, and nothing reached
#           it, because tests/test_m08_output.sh links `sed` into its stub PATH
#           and never feeds a retained document (`grep -c retained` -> 0).
#           This case closes the hole for the whole branch, not just for `sed`:
#           the stub PATH carries ONLY the preflighted pair -- the interpreter
#           is reached as `/bin/bash` by ABSOLUTE path, so it need not be on
#           PATH at all -- and the NEXT unguarded external fails here too.
#           ROUND-7 FINDING 5: this banner used to say the stub also carried
#           `cat`, six lines above the round-6 comment recording that it no
#           longer does. check_refs.py cannot see a comment contradicted by
#           its own file.
#           ROUND-7 FINDING 7: the `cat` calls that round 6 removed sat at
#           lines 17 and 19 of HEAD's report.sh (`git show HEAD:./scripts/report.sh`).
#           Earlier notes cited 27/29, which resolve to comment text in the
#           current file and to nothing in any committed state.
echo "CASE 14: the RETAINED section renders with only the preflighted externals on PATH"
HERMETIC_DIR="$(o7_mktemp_d)"
# EXACTLY the pair scripts/output.sh:112 preflights -- not one binary more.
# ROUND-6 FINDING 1: this stub used to carry `cat` and `bash` as well, so the
# banner's "only the preflighted externals" was false and an unguarded `cat`
# in scripts/report.sh's masking-rationale banner survived underneath it
# (ROUND-16 FINDING 9:
# this said `:27`, SIX LINES BELOW the correction that already records the
# true lines as 17 and 19 -- `git show HEAD:./scripts/report.sh` line 17 is
# `INPUT="$(cat "$1")"`, line 19 is `INPUT="$(cat)"`, and line 27 is a
# section banner. The instance was fixed and the copy three sentences down was
# not: this item's signature defect, inside the comment recording the fix).
# The interpreter is reached
# as /bin/bash by ABSOLUTE path below, so it does not need to be on PATH.
for _b in jq column; do
  ln -sf "$(command -v "$_b")" "$HERMETIC_DIR/$_b"
done
OUT_HERMETIC="$(env -i PATH="$HERMETIC_DIR" HOME="$HERMETIC_DIR" \
                /bin/bash scripts/report.sh "$RETAINED_JSON" 2>&1)"; RC_HERMETIC=$?
BLOCK_HERMETIC="$(retained_section "$(after_json "$OUT_HERMETIC")")"

[ "$RC_HERMETIC" -eq 0 ]
check "exit 0 with ONLY the preflighted jq+column on PATH (got $RC_HERMETIC)" $?
# THE STDIN FORM IS THE ONE output.sh:247 ACTUALLY USES, and it is a DIFFERENT
# line of report.sh (the `else` branch). Covering only the argument form would
# leave the shipped call path untested. ROUND-6 FINDING 1.
OUT_HERM_STDIN="$(env -i PATH="$HERMETIC_DIR" HOME="$HERMETIC_DIR" \
                  /bin/bash scripts/report.sh < "$RETAINED_JSON" 2>&1)"; RC_HERM_STDIN=$?
[ "$RC_HERM_STDIN" -eq 0 ]
check "exit 0 on the STDIN form with only jq+column on PATH (got $RC_HERM_STDIN)" $?
# ANCHORED THROUGH THE SECTION EXTRACTOR, exactly as the argument form is.
# ROUND-7 FINDING 6: this was an unanchored `grep -qE 'bastion'` over the WHOLE
# output, and `bastion` occurs at output lines 14, 25, 32 and 33 -- inside the
# JSON pass-through and the generic table -- BEFORE the section's own row at
# line 41. It would have stayed green if the retained section were dropped in
# the stdin path only, which is precisely the defect it is named for.
BLOCK_HERM_STDIN="$(retained_section "$(after_json "$OUT_HERM_STDIN")")"
grep -qE '^ *bastion +deliberate' <<< "$BLOCK_HERM_STDIN"
check "the STDIN form still renders the level list (anchored in the SECTION)" $?
grep -q 'command not found' <<< "$OUT_HERMETIC"
[ $? -ne 0 ]
check "no 'command not found' anywhere in the output" $?
grep -qE '^ *bastion +deliberate' <<< "$BLOCK_HERMETIC"
check "the LEVEL LIST still renders -- bastion is present and labelled" $?
grep -qE '^ *egress +implied' <<< "$BLOCK_HERMETIC"
check "the sugar-driven retain still renders under the hermetic PATH" $?
# SELF-PROOF: the stub PATH really is restricted. If HERMETIC_DIR had leaked
# the ambient PATH, every assertion above would pass while proving nothing --
# the exact vacuity this suite has already been bitten by seven times.
env -i PATH="$HERMETIC_DIR" /bin/bash -c 'command -v sed' >/dev/null 2>&1
[ $? -ne 0 ]
check "SELF-PROOF: sed is genuinely ABSENT from the stub PATH" $?
env -i PATH="$HERMETIC_DIR" /bin/bash -c 'command -v jq' >/dev/null 2>&1
check "SELF-PROOF: jq IS present, so the stub PATH is usable and the case cannot pass by crashing early" $?
rm -rf "$HERMETIC_DIR"

echo
# CASE 15 — A BAD PATH MUST BE LOUD, NOT AN EMPTY REPORT AT rc 0.
#           ROUND-7 REVIEW, FINDING 1. `$(<"$1")` is NOT equivalent to
#           `$(cat "$1")` for a DIRECTORY: open(2) succeeds, the read fails,
#           bash yields an empty string AND STATUS 0, so `set -e` never trips
#           and the script printed `(no outputs)` at rc 0 -- the fail-silent
#           mode this file's own comments call the worst available. The `cat`
#           form exited 1 with "Is a directory". The round-6 equivalence proof
#           compared 11 WELL-FORMED REGULAR FILES and so could not see this.
echo "CASE 15: a directory or an unreadable path fails LOUDLY"
BADDIR="$(o7_mktemp_d)"
OUT_DIR="$(bash scripts/report.sh "$BADDIR" 2>&1)"; RC_DIR=$?
[ "$RC_DIR" -ne 0 ]
check "a DIRECTORY as the argument exits non-zero (got $RC_DIR)" $?
# ANCHORED ON THE RENDERED TOKEN `(no outputs)`, PARENTHESES INCLUDED.
# Every one of these assertions was `grep -q 'no outputs'`, and round-15 F5's
# new rejection message ends "...pass `{}` if the state really has no
# outputs." -- so eight NEGATIVE assertions ("does NOT render an empty
# report") started matching the REJECTION that proves they hold, and went red
# on correct behaviour. A bare substring that also occurs in the message under
# test is not evidence about the render. This is the unanchored-grep class in
# its eighth instance in this item (round-7 F6, round-13 F7, and here across
# the whole file), fixed as a CLASS rather than at the site that failed.
grep -qF '(no outputs)' <<< "$OUT_DIR"
[ $? -ne 0 ]
check "a DIRECTORY does not render an empty report body" $?
# ROUND-11 FINDING 4: round 10's clause-3 greps went on the missing and
# unreadable arms only, while the sentence below claimed the BRANCH was closed.
# The DIRECTORY arm is the third rejection path here and carried only the
# rc/no-outputs pair -- deleting `reject_directory` from the argument branch
# leaks "read: 0: read error: Is a directory" and was caught incidentally,
# never by a clause-3 assertion. Three arms, three pins.
grep -q '^report: FAILED' <<< "$OUT_DIR"
check "a DIRECTORY fails in report.sh's OWN voice (clause 3)" $?
grep -qE "$P_STDIN_LEAK" <<< "$OUT_DIR"
[ $? -ne 0 ]
check "a DIRECTORY leaks NO bash internals (clause 3)" $?
OUT_MISS="$(bash scripts/report.sh "$BADDIR/does-not-exist.json" 2>&1)"; RC_MISS=$?
[ "$RC_MISS" -ne 0 ]
check "a MISSING file exits non-zero (got $RC_MISS)" $?
# ROUND-10 FINDING 2. The three `-ne 0` assertions on this branch are satisfied
# by the BARE REDIRECT failing, so the `[ ! -r "$1" ]` guard they are supposed
# to pin was UNFALSIFIABLE: replacing it with `if false; then` left this suite
# at 100 passed / 0 failed while the mutant printed
#   .../report.sh: line 102: /nonexistent/x.json: No such file or directory
# -- a leak of bash internals, which is contract clause 3, asserted on the
# stdin branch (CASES 17 and 18) and nowhere on this one. One branch at a time
# is the round-9 F1 shape. ROUND-11 FINDING 4 corrected what this sentence
# used to claim -- that "these two arms close it on the argument branch" --
# which overstated by one arm: the branch has THREE rejection paths (directory,
# missing, unreadable), and the directory arm got its clause-3 pins only at
# round 11, one round after the sentence declared the branch closed.
grep -q '^report: FAILED' <<< "$OUT_MISS"
check "a MISSING file fails in report.sh's OWN voice (clause 3)" $?
grep -qE "$P_MISS_LEAK" <<< "$OUT_MISS"
[ $? -ne 0 ]
check "a MISSING file leaks NO bash internals (clause 3)" $?
UNREADABLE="$BADDIR/noperm.json"
printf '{}' > "$UNREADABLE"; chmod 000 "$UNREADABLE"
OUT_PERM="$(bash scripts/report.sh "$UNREADABLE" 2>&1)"; RC_PERM=$?
# SELF-PROOF: root ignores the permission bit, so assert the precondition
# rather than silently testing nothing.
if [ -r "$UNREADABLE" ]; then
  check "SELF-PROOF SKIPPED-AS-FAILURE: the unreadable fixture IS readable (running as root?)" 1
else
  check "SELF-PROOF: the fixture is genuinely unreadable" 0
  [ "$RC_PERM" -ne 0 ]
  check "an UNREADABLE file exits non-zero (got $RC_PERM)" $?
  grep -q '^report: FAILED' <<< "$OUT_PERM"
  check "an UNREADABLE file fails in report.sh's OWN voice (clause 3)" $?
  grep -qE "$P_PERM_LEAK" <<< "$OUT_PERM"
  [ $? -ne 0 ]
  check "an UNREADABLE file leaks NO bash internals (clause 3)" $?
fi
chmod 644 "$UNREADABLE"; rm -rf "$BADDIR"

# ROUND-8 FINDING 2. The round-7 guard was `[ ! -f "$1" ] || [ ! -r "$1" ]`,
# which rejects every input that is READABLE BUT NOT A REGULAR FILE -- the
# `cat` form this file is supposed to be equivalent to accepts all of them.
# Measured divergences, control = this file with the read block swapped back to
# `cat`: process substitution (/proc/self/fd/N), a FIFO, and a character device
# each gave the full 1214-byte report at rc 0 on the control and `report:
# FAILED -- "..." is not a readable file.` at rc 1 here. Round 7's own
# equivalence proof used 14 REGULAR FILES and so could not see it, which is the
# identical scoping error round 7 diagnosed in round 6's 11-file proof. The
# guard must reject what actually misbehaves -- a DIRECTORY -- not every
# non-regular shape.
FIFO_DIR="$(o7_mktemp_d)"; mkfifo "$FIFO_DIR/out.json"
# THE WRITER MUST NOT HOLD THE COMMAND-SUBSTITUTION PIPE. A bare
# `( cat ... > fifo & )` inherits fd 2, and `$( ... 2>&1 )` then waits for EVERY
# holder of that pipe to close it -- so if report.sh rejects the FIFO without
# ever opening it, the writer blocks on open(2) forever and the SUITE DEADLOCKS
# instead of failing. Measured: the red run hung past 120s. Detach fd 1/2 and
# bound both sides with `timeout`, so a regression here fails LOUDLY and fast.
( cat "$RETAINED_JSON" > "$FIFO_DIR/out.json" 2>/dev/null & ) >/dev/null 2>&1 </dev/null
OUT_FIFO="$(timeout 30 bash scripts/report.sh "$FIFO_DIR/out.json" 2>&1)"; RC_FIFO=$?
[ "$RC_FIFO" -eq 0 ]
check "a FIFO argument is ACCEPTED and exits 0 (got $RC_FIFO)" $?
BLOCK_FIFO="$(retained_section "$(after_json "$OUT_FIFO")")"
grep -qE '^ *bastion +deliberate' <<< "$BLOCK_FIFO"
check "a FIFO argument renders the RETAINED section (anchored in the SECTION)" $?
# SELF-PROOF: the fixture really is a FIFO and NOT a regular file, so this arm
# cannot pass by silently testing the regular-file path.
[ -p "$FIFO_DIR/out.json" ] && [ ! -f "$FIFO_DIR/out.json" ]
check "SELF-PROOF: the fixture is a FIFO and is not a regular file" $?
# Drain any writer still blocked on open(2), so a FAILING arm leaves no stray
# `cat` behind.
# ROUND-16 FINDING 6 -- THIS RAN IN FULL ON EVERY PASSING RUN AND COST 30 OF
# THE SUITE'S 33 SECONDS. The parenthetical that stood here, "(i.e. report.sh
# never read it)", was false: on the SUCCESS path report.sh has already read
# the FIFO and the writer has already exited, so this `cat` blocks for the
# whole timeout waiting for a writer that will never come. Round 15 raised
# every short bound 8->30s to mitigate an unreproduced flake and nobody costed
# it -- it quadrupled this suite and added roughly six minutes to
# tests/mutate_o07.py, which runs the suite fourteen times. A mitigation with
# an unmeasured cost is half a decision.
# The drain is only needed when the arm FAILED, so it is now conditional, and
# the bound is 5s because nothing legitimately waits here at all.
if [ "$RC_FIFO" -ne 0 ]; then
  timeout 5 cat "$FIFO_DIR/out.json" >/dev/null 2>&1 || true
fi
rm -rf "$FIFO_DIR"

OUT_PSUB="$(bash scripts/report.sh <(cat "$RETAINED_JSON") 2>&1)"; RC_PSUB=$?
[ "$RC_PSUB" -eq 0 ]
check "PROCESS SUBSTITUTION as the argument exits 0 (got $RC_PSUB)" $?
BLOCK_PSUB="$(retained_section "$(after_json "$OUT_PSUB")")"
grep -qE '^ *bastion +deliberate' <<< "$BLOCK_PSUB"
check "process substitution renders the RETAINED section" $?
# SELF-PROOF: /dev/fd/N really is not a regular file on this platform -- if it
# were, the arm above would prove nothing about the non-regular path.
bash -c '[ ! -f "$1" ]' _ <(printf '{}')
check "SELF-PROOF: a /dev/fd/N process-substitution path is NOT a regular file" $?

# ROUND-15 FINDING 5 CHANGED WHAT THIS ARM CAN ASSERT, AND THE CHANGE IS A
# CONTRACT DECISION, NOT A TEST ADJUSTED TO FIT.
# It used to assert rc 0 for `/dev/null`, on the clause-1 argument that `cat
# /dev/null` also succeeds. An empty DOCUMENT is now rejected wherever it
# comes from, /dev/null included, so that verdict is deliberately gone --
# recorded in clause 1 as the SECOND divergence from `cat`.
# WHAT STILL MATTERS, AND IS WHAT THIS ARM ALWAYS MEANT: a readable character
# device must not be rejected by a PATH or DESCRIPTOR guard. The rejection has
# to come from the CONTENT, and the message is the only thing that proves
# which guard fired. Asserting the message rather than the rc keeps the
# property and drops the part that is no longer true.
OUT_DEVNULL="$(bash scripts/report.sh /dev/null 2>&1)"; RC_DEVNULL=$?
grep -q 'the document is empty' <<< "$OUT_DEVNULL"
check "/dev/null is rejected for its CONTENT, with the empty-document message (rc $RC_DEVNULL)" $?
grep -qE "$P_PATH_GUARD" <<< "$OUT_DEVNULL"
[ $? -ne 0 ]
check "/dev/null is NOT rejected by any path or descriptor guard" $?

echo
# CASE 16 — THE STDIN PATH MUST NOT DEPEND ON RE-OPENING /dev/stdin.
#           ROUND-7 REVIEW, FINDING 2. `$(</dev/stdin)` RE-OPENS the path,
#           which fails with ENXIO when fd 0 is a SOCKET -- measured: the
#           report was LOST ENTIRELY (rc 1, zero bytes of stdout) where the
#           `cat` form returned the full report at rc 0. scripts/output.sh
#           feeds report.sh on stdin, so any parent handing it a socketpair
#           (socket-activated runners, some ssh/CI process wrappers) lost the
#           report. Reading fd 0 DIRECTLY has no such dependency.
echo "CASE 16: the stdin form works when fd 0 is a SOCKET, not just a file"
SOCK_PY="$(o7_mktemp_d)/sock.py"
cat > "$SOCK_PY" <<'SOCKEOF'
import socket, subprocess, sys
data = open(sys.argv[2], 'rb').read()
a, b = socket.socketpair()
a.sendall(data); a.shutdown(socket.SHUT_WR)
p = subprocess.run(['bash', sys.argv[1]], stdin=b.fileno(),
                   stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
sys.stdout.write(p.stdout.decode('utf-8', 'replace'))
sys.exit(p.returncode)
SOCKEOF
OUT_SOCK="$(python3 -I "$SOCK_PY" scripts/report.sh "$RETAINED_JSON" 2>/dev/null)"; RC_SOCK=$?
[ "$RC_SOCK" -eq 0 ]
check "exit 0 when stdin is a socket (got $RC_SOCK)" $?
BLOCK_SOCK="$(retained_section "$(after_json "$OUT_SOCK")")"
grep -qE '^ *bastion +deliberate' <<< "$BLOCK_SOCK"
check "the RETAINED SECTION renders from a socket stdin" $?
# SELF-PROOF, THROUGH THE SAME MECHANISM. ROUND-8 FINDING 7: this used to run
# socketpair() in a FRESH python3 and assert the fd was a socket THERE, which
# proves a sibling rather than the thing under test -- if
# `subprocess.run(stdin=b.fileno())` ever degraded to a pipe, the case would
# stay green while exercising the pipe path. (The same shape round-5 finding 2
# found in test_n09_guide.sh CASE 8.) So re-run the HELPER ITSELF with a
# payload that asserts fd 0 is a socket, and require rc 0.
SOCK_PROBE="$(dirname "$SOCK_PY")/is_sock.sh"
printf '%s\n' '[ -S /dev/stdin ]' > "$SOCK_PROBE"
python3 -I "$SOCK_PY" "$SOCK_PROBE" "$RETAINED_JSON" >/dev/null 2>&1
check "SELF-PROOF: the helper hands its CHILD a socket on fd 0 (-S /dev/stdin)" $?
# And the converse, so the probe itself is not vacuously true everywhere.
bash "$SOCK_PROBE" < "$RETAINED_JSON"
[ $? -ne 0 ]
check "SELF-PROOF: the same probe is FALSE for a regular-file stdin" $?
rm -rf "$(dirname "$SOCK_PY")"

echo
# CASE 17 — A CLOSED fd 0 MUST PRODUCE report.sh's OWN MESSAGE, NOT BASH
#           INTERNALS. ROUND-8 FINDING 3. The round-7 read loop was
#           `while IFS= read -r _line || [ -n "$_line" ]`, and when `read`
#           fails BEFORE assigning -- which is what a closed fd 0 does -- the
#           `|| [ -n "$_line" ]` tail dereferences an unset variable under
#           `set -u`. Measured on the shipped bytes:
#               scripts/report.sh: line 56: read: 0: read error: Bad file descriptor
#               scripts/report.sh: line 56: _line: unbound variable
#           i.e. bash internals naming a line number, on the surface R-8 exists
#           to make legible. It also falsified the tracker row's enumeration
#           "pipe / here-string / regular-file / closed stdin all rc=0":
#           closed stdin was rc 1, and that row has been corrected.
echo "CASE 17: a CLOSED stdin fails with report.sh's own message"
OUT_CLOSED="$(bash scripts/report.sh 0<&- 2>&1)"; RC_CLOSED=$?
[ "$RC_CLOSED" -ne 0 ]
check "a CLOSED fd 0 exits non-zero (got $RC_CLOSED)" $?
grep -q 'unbound variable' <<< "$OUT_CLOSED"
[ $? -ne 0 ]
check "no 'unbound variable' leaks from the read loop" $?
grep -q "$P_READ_ERROR_BARE" <<< "$OUT_CLOSED"
[ $? -ne 0 ]
check "no bare bash 'read error' leaks to the operator" $?
grep -q '^report: FAILED' <<< "$OUT_CLOSED"
check "the operator gets report.sh's own 'report: FAILED' line" $?
# SELF-PROOF: an EOF-at-once stdin is a DIFFERENT case from a CLOSED one, and
# the two must be told apart by the MESSAGE.
# This arm used to assert rc 0 and said so in terms -- "the guard above cannot
# be a blanket rejection of empty input". Round-15 F5 made it exactly that,
# ON PURPOSE: an empty document is a failed `terraform output -json`, not a
# state with no outputs. So the rc is no longer the discriminator and the
# message is: a CLOSED fd 0 gets the closed-stdin message, an EOF one gets the
# empty-document message. That is the distinction this self-proof exists for,
# and it survives the contract change intact.
OUT_EOF="$(bash scripts/report.sh < /dev/null 2>&1)"; RC_EOF=$?
grep -q 'the document is empty' <<< "$OUT_EOF"
check "SELF-PROOF: </dev/null (EOF) is rejected for CONTENT, not as a closed fd (rc $RC_EOF)" $?
grep -qE "$P_CLOSED_FD_GUARD" <<< "$OUT_EOF"
[ $? -ne 0 ]
check "SELF-PROOF: an EOF stdin is NOT caught by the closed-fd guard" $?

# ROUND-11 FINDING 1. A WRITE-ONLY fd 0 is a FIFTH stdin shape, and it defeated
# the `[ -r /dev/stdin ]` guard outright: that is a PATH test -- it resolves
# /proc/self/fd/0 to the target file and reads THAT file's mode -- so it
# returns TRUE for a descriptor that cannot be read from. Measured on the
# shipped bytes before the fix:
#   $ bash scripts/report.sh 0>/dev/null
#   scripts/report.sh: line 91: read: 0: read error: Bad file descriptor
#   (no outputs)                                                    AT rc 0
# That is clause 3 (a leaked bash internal, with a line number) and clause 2
# (fail-silent at rc 0) in one shape. Round 10's 73-comparison sweep could not
# see it: its six stdin shapes did not include this one, and the `cat` control
# is ALSO silent here -- `cat 0>/dev/null` is empty at rc 0 -- so equivalence
# with `cat` is not the test. Clause 2 is, and it says reject loudly.
OUT_WO="$(bash scripts/report.sh 0>/dev/null 2>&1)"; RC_WO=$?
[ "$RC_WO" -ne 0 ]
check "a WRITE-ONLY fd 0 exits non-zero (got $RC_WO)" $?
grep -qE "$P_WRONLY_LEAK" <<< "$OUT_WO"
[ $? -ne 0 ]
check "a WRITE-ONLY fd 0 leaks NO bash internals (clause 3)" $?
grep -q '^report: FAILED' <<< "$OUT_WO"
check "a WRITE-ONLY fd 0 gets report.sh's own 'report: FAILED' line" $?
# ROUND-12 FINDING 6: `[ -r /dev/stdin ]` exists ONLY to choose between these
# two sentences, and nothing asserted either of them -- collapsing both arms to
# the single "stdin is closed" line left the suite at 124/0. The sole purpose
# of a line is exactly what has to be pinned.
grep -q 'opened write-only?' <<< "$OUT_WO"
check "a WRITE-ONLY fd 0 is NAMED as write-only, not reported as closed" $?
grep -q 'stdin is closed' <<< "$OUT_CLOSED"
check "a CLOSED fd 0 is NAMED as closed, not as write-only" $?
grep -qF '(no outputs)' <<< "$OUT_WO"
[ $? -ne 0 ]
check "a WRITE-ONLY fd 0 does not render an empty report body (clause 2)" $?
# SELF-PROOF: the probe that replaces `[ -r /dev/stdin ]` must not reject the
# readable shapes, and must not CONSUME from them. A here-string (the shape
# scripts/output.sh:247 actually uses) is the one to prove, because a probe
# that ate a byte would corrupt the document silently rather than loudly.
OUT_HS="$(bash scripts/report.sh <<< "$(cat "$RETAINED_JSON")" 2>&1)"; RC_HS=$?
[ "$RC_HS" -eq 0 ]
check "SELF-PROOF: a here-string stdin still exits 0 after the probe (got $RC_HS)" $?
[ "$OUT_HS" = "$(bash scripts/report.sh "$RETAINED_JSON" 2>&1)" ]
check "SELF-PROOF: the probe consumes nothing -- here-string renders byte-identically" $?

# ROUND-11 FINDING 1, SECOND HALF -- FOUND BY ME WHILE FIXING THE FIRST, AND
# ON THE OTHER BRANCH. The reviewer's shape was a write-only fd 0; probing the
# CLASS turned up a readable PATH whose read(2) fails. Measured on the shipped
# bytes before the fix:
#   $ bash scripts/report.sh /proc/self/mem
#   scripts/report.sh: line 91: read: 0: read error: Input/output error
#   (no outputs)                                                    AT rc 0
#   $ cat /proc/self/mem        -> rc 1, "Input/output error"
# `[ -r "$1" ]` passes (the MODE is readable), and `read -N 0` cannot see it
# either -- a zero-byte read never touches the device. Fixing the stdin branch
# alone would have been round-9 F1 all over again, one round after round 10
# flagged me for exactly that on exactly this file.
EIO_PATH=/proc/self/mem
if [ -r "$EIO_PATH" ] && ! { IFS= read -r -N 1 _p < "$EIO_PATH"; } 2>/dev/null; then
  check "SELF-PROOF: $EIO_PATH is readable by MODE but errors on read(2)" 0
  OUT_EIO="$(bash scripts/report.sh "$EIO_PATH" 2>&1)"; RC_EIO=$?
  [ "$RC_EIO" -ne 0 ]
  check "a readable PATH whose read(2) FAILS exits non-zero (got $RC_EIO)" $?
  grep -qE "$P_STDIN_LEAK" <<< "$OUT_EIO"
  [ $? -ne 0 ]
  check "a failing read(2) on the ARGUMENT branch leaks no bash internals" $?
  grep -q '^report: FAILED' <<< "$OUT_EIO"
  check "a failing read(2) on the ARGUMENT branch uses report.sh's own voice" $?
  grep -qF '(no outputs)' <<< "$OUT_EIO"
  [ $? -ne 0 ]
  check "a failing read(2) does not render an empty report body (clause 2)" $?
else
  check "SELF-PROOF SKIPPED-AS-FAILURE: $EIO_PATH is not the readable-but-erroring fixture this arm needs" 1
fi
# SELF-PROOF, AND THE REGRESSION THIS FIX COULD EASILY HAVE CAUSED: the probe
# re-OPENS the path, so it must never run on a stream, where a separate open
# consumes bytes the real read then never sees. It is gated on `[ -f "$2" ]`
# -- the PATH parameter; this sentence said `$1` until ROUND-12 FINDING 7.
# A FIFO argument must still render in full.
FIFO_DIR="$(o7_mktemp_d)"; FIFO_ARG="$FIFO_DIR/fifo.json"
mkfifo "$FIFO_ARG"
( cat "$RETAINED_JSON" > "$FIFO_ARG" 2>/dev/null & )
OUT_FIFO_ARG="$(timeout 30 bash scripts/report.sh "$FIFO_ARG" 2>&1)"; RC_FIFO_ARG=$?
[ "$RC_FIFO_ARG" -eq 0 ]
check "SELF-PROOF: a FIFO ARGUMENT still exits 0 -- the probe stole no bytes (got $RC_FIFO_ARG)" $?
[ "$OUT_FIFO_ARG" = "$(bash scripts/report.sh "$RETAINED_JSON" 2>&1)" ]
check "SELF-PROOF: the FIFO argument renders byte-identically to the file" $?
rm -rf "$FIFO_DIR"
# SELF-PROOF: an EMPTY regular file reads cleanly to EOF, and the probe must
# distinguish "read failed" from "nothing to read".
# ROUND-15 FINDING 5 CHANGED THE VERDICT BUT NOT THE PROPERTY. This arm used
# to assert rc 0 -- an empty document was RENDERED as `(no outputs)`, which is
# clause 2's fail-silent on the one surface R-8 exists to make loud: a
# truncated or failed `terraform output -json > out.json` was indistinguishable
# from "this state has no outputs". An empty document is NOT `{}`. It is now
# rejected, so what this self-proof pins is the DISTINCTION ITSELF: the empty
# stream gets the EMPTY-DOCUMENT message, never the could-not-be-read one,
# which is what proves the probe is still telling the two apart rather than
# collapsing them into one rejection.
EMPTY_DIR="$(o7_mktemp_d)"; : > "$EMPTY_DIR/empty.json"
OUT_EMPTY="$(bash scripts/report.sh "$EMPTY_DIR/empty.json" 2>&1)"; RC_EMPTY=$?
[ "$RC_EMPTY" -ne 0 ]
check "an EMPTY regular file is REJECTED, not rendered as (no outputs) (got rc $RC_EMPTY)" $?
grep -q 'the document is empty' <<< "$OUT_EMPTY"
check "SELF-PROOF: an empty file gets the EMPTY-DOCUMENT message..." $?
grep -qE "$P_EMPTYFILE_LEAK" <<< "$OUT_EMPTY"
[ $? -ne 0 ]
check "SELF-PROOF: ...and NOT the could-not-be-read one, so the probe still distinguishes them" $?
rm -rf "$EMPTY_DIR"

echo
# CASE 18 — THE DIRECTORY GUARD MUST COVER *BOTH* BRANCHES.
#           ROUND-9 FINDING 1, and the FIFTH consecutive defect in this one
#           block (rounds 5, 6, 7, 8, 9). Round 7 fixed `$(<dir)` on the
#           ARGUMENT branch; the STDIN branch kept the same fail-silent:
#               exec 0</some/dir; bash scripts/report.sh
#           printed `read: 0: read error: Is a directory`, then `(no outputs)`,
#           AND EXITED 0, where the `cat` control exits 1. That falsified two
#           of the four clauses of this file's own contract -- "REJECT, LOUDLY,
#           what silently yields nothing. A DIRECTORY is the case" and "NEVER
#           LEAK BASH INTERNALS" -- and was a 34th divergence against a "0
#           differences" equivalence claim.
#
#           THE FIX IS THE CLASS, NOT THE INSTANCE: both branches now call one
#           `reject_directory` helper. Fixing one branch at a time is what
#           produced five rounds of this.
echo "CASE 18: a DIRECTORY on fd 0 fails as loudly as a directory argument"
DIRFD="$(o7_mktemp_d)"
OUT_DIRFD="$(bash -c 'exec 0<"$1"; bash scripts/report.sh' _ "$DIRFD" 2>&1)"; RC_DIRFD=$?
[ "$RC_DIRFD" -ne 0 ]
check "a DIRECTORY on fd 0 exits non-zero (got $RC_DIRFD)" $?
grep -qF '(no outputs)' <<< "$OUT_DIRFD"
[ $? -ne 0 ]
check "a DIRECTORY on fd 0 does not render an empty report at rc 0" $?
grep -qE "$P_DIRFD_LEAK" <<< "$OUT_DIRFD"
[ $? -ne 0 ]
check "no bash internals leak from the stdin branch" $?
grep -q '^report: FAILED' <<< "$OUT_DIRFD"
check "the operator gets report.sh's own 'report: FAILED' line" $?
# ROUND-12 FINDING 2. The four assertions above all passed while the message
# was WRONG, which is why this one exists. Round 11 put the `read -N 0` probe
# AHEAD of the directory guard, and `read -N 0` returns 1 on a directory fd
# (measured), so the probe fired first and `[ -r /dev/stdin ]` -- TRUE for a
# directory -- selected the write-only wording:
#   report: FAILED — stdin is not readable (opened write-only?), ...
# `reject_directory "stdin" /dev/stdin` became DEAD CODE: replacing it with `:`
# left the suite at 124/0. A guard that cannot run is not a guard, and the
# contract banner counted it as one of five.
grep -q 'is a directory, not a JSON document' <<< "$OUT_DIRFD"
check "the message SAYS directory, not 'opened write-only?' (the guard really ran)" $?
grep -q "$P_WRITE_ONLY_WORD" <<< "$OUT_DIRFD"
[ $? -ne 0 ]
check "the directory case does not borrow the write-only wording" $?
# SELF-PROOF: fd 0 really was a directory for that child -- otherwise the case
# would pass while testing an ordinary empty stdin.
bash -c 'exec 0<"$1"; [ -d /dev/stdin ]' _ "$DIRFD"
check "SELF-PROOF: fd 0 genuinely IS a directory in that invocation" $?
# ... and the same probe must be FALSE for a pipe, or it proves nothing.
printf '{}' | bash -c '[ -d /dev/stdin ]'
[ $? -ne 0 ]
check "SELF-PROOF: the same probe is FALSE when fd 0 is a pipe" $?
rmdir "$DIRFD"

# ROUND-12 FINDING 3 AND 4, AND THE SECOND TIME I HAVE WRITTEN AN
# "I COULD NOT CONSTRUCT ONE" CLAIM THAT A REVIEWER THEN CONSTRUCTED. Round 11
# recorded a stream whose read(2) fails mid-flight as unreachable-in-practice.
# A LISTENING unix socket on fd 0 is one: `read -N 0` returns 0, so the
# descriptor probe passes, and the first real read fails with EINVAL --
#   RC=0, "(no outputs)", "report.sh: line 105: read: 0: read error: Invalid argument"
# -- clause 2 and clause 3 broken together, on the branch round 11's comment
# declared closed. It also kills the `_line=""` mutant (round-11 F2 was filed
# as an unprovable gap; it is a coverage gap WITH a fixture, R-30 answer (1)).
# ROUND-12 FINDING 8 is the ARGUMENT-side twin of this case: `/dev/fd/N`
# naming a listening socket is a PATH `cat` accepts (both exit 1 on it), but
# the rejection came from bash's own redirect -- "line 228: /dev/fd/3: No such
# device or address" -- which clause 3 forbids unconditionally. The fixture
# below hands the same socket over BY PATH.
# CASE 21 — A STREAM THAT PASSES EVERY GUARD AND THEN FAILS ON READ.
#           ROUND-12 FINDINGS 3, 4 and 8.
echo "CASE 21: a stream whose read(2) FAILS is rejected, not rendered empty"
SOCK_OUT="$(timeout 30 python3 -I tests/data/listening_socket_stdin.py scripts/report.sh 2>&1)"
grep -q "$P_RC_ZERO" <<< "$SOCK_OUT"
[ $? -ne 0 ]
check "a LISTENING-socket stdin does not exit 0 (clause 2)" $?
grep -qE "$P_STDIN_LEAK" <<< "$SOCK_OUT"
[ $? -ne 0 ]
check "a LISTENING-socket stdin leaks no bash internals (clause 3)" $?
# ANCHORED TO EITHER A LINE START OR THE FIXTURE'S OWN WRAPPER. The socket
# fixtures print `STDERR<<<...>>>` around the captured stream, so the message
# is NOT at a line start here and a bare `^` would fail on correct output --
# which is what happened when round-16 F8's anchoring swept the whole file.
# The point of anchoring is that `report: FAILED` must START the message, not
# appear anywhere in it; `(^|STDERR<<<)` says exactly that for this capture
# shape instead of weakening back to a bare substring.
grep -qE '(^|STDERR<<<)report: FAILED' <<< "$SOCK_OUT"
check "a LISTENING-socket stdin gets report.sh's own voice" $?
# ROUND-15: THE MESSAGE, NOT JUST THE FACT OF A REJECTION -- AND THIS CLOSES
# A GAP ROUND-15 F5's OWN FIX OPENED.
# Once an EMPTY DOCUMENT is rejected, a stream that FAILS also arrives at that
# guard with an empty INPUT, so "some rejection happened" stopped
# distinguishing the two. MEASURED by tests/mutate_o07.py: with the post-slurp
# probe disabled, the whole suite stayed GREEN at 178/0 -- the probe had been
# made redundant by a fix written four findings later, and a mutant that
# survives is a question, not a verdict (R-30). The answer here is (1), a real
# coverage gap: a failing read is NOT an empty document, and telling the
# operator "the document is empty" when the stream died sends them to the
# wrong file. The probe earns its place by producing the RIGHT sentence, so
# that is what is asserted.
grep -q 'the input stream could not be read' <<< "$SOCK_OUT"
check "a failing stream says the STREAM could not be read..." $?
grep -q 'the document is empty' <<< "$SOCK_OUT"
[ $? -ne 0 ]
check "...and NOT that the document is empty -- the two causes stay distinct" $?
grep -qF '(no outputs)' <<< "$SOCK_OUT"
[ $? -ne 0 ]
check "a LISTENING-socket stdin renders no empty report body" $?
# SELF-PROOF: the fixture really did hand over a socket that the DESCRIPTOR
# probe accepts -- otherwise this case would be re-testing the closed-fd guard.
SOCK_DIR="$(o7_mktemp_d)"
printf '%s\n' 'IFS= read -r -N 0 _p && echo PROBE_PASSED || echo PROBE_REJECTED' > "$SOCK_DIR/probe.sh"
SOCK_PROBE="$(timeout 30 python3 -I tests/data/listening_socket_stdin.py "$SOCK_DIR/probe.sh" 2>&1)"
grep -q 'PROBE_PASSED' <<< "$SOCK_PROBE"
check "SELF-PROOF: \`read -N 0\` ACCEPTS this socket, so the later guard is what rejects it" $?
rm -rf "$SOCK_DIR"

# ROUND-13 FINDING 7 -- BOTH `RC=` GREPS IN THIS CASE ARE NOW ANCHORED.
# `$ARG_SOCK` carries BOTH `RC=` and `CAT_RC=` (the fixture prints the `cat`
# control so clause 1 can be proven), so unanchored `grep -q 'RC=0'` would
# match a `CAT_RC=0` line and fail the assertion for the wrong reason. It
# fails SAFE -- the test would go red, not green -- but it is the
# unanchored-grep class round-7 F6 named, and an assertion that can fire on a
# string it was not written about is not evidence of what its label says.
# ROUND-12 FINDING 8 -- the same socket, passed as a FILE ARGUMENT.
ARG_SOCK="$(timeout 30 python3 -I tests/data/listening_socket_arg.py scripts/report.sh 2>&1)"
grep -q "$P_RC_ZERO" <<< "$ARG_SOCK"
[ $? -ne 0 ]
check "a /dev/fd/N socket ARGUMENT exits non-zero" $?
grep -qE "$P_SOCK_ARG_LEAK" <<< "$ARG_SOCK"
[ $? -ne 0 ]
check "a /dev/fd/N socket ARGUMENT leaks no bash internals (clause 3)" $?
grep -qE '(^|STDERR<<<)report: FAILED' <<< "$ARG_SOCK"
check "a /dev/fd/N socket ARGUMENT gets report.sh's own voice" $?
# SELF-PROOF: `cat` also rejects this path, so clause 1 is not being broken --
# the fix changes the WORDING of a rejection both forms make, not the verdict.
grep -q 'CAT_RC=1' <<< "$ARG_SOCK"
check "SELF-PROOF: \`cat\` rejects the same path, so this is a clause-3 fix only" $?

echo

echo
# CASE 19 — THE TWO CONTRACT CLAUSES NOTHING PINNED.
#           ROUND-9 FINDING 6. scripts/report.sh's contract enumerates SYMLINK
#           in clause 1 and "STRIP TRAILING NEWLINES exactly as $(cat ...) does"
#           as clause 4, and claimed both were "pinned by CASES 15-17".
#           Measured by the reviewer: `grep -ni 'symlink\|ln -s'` matched only
#           CASE 14's hermetic stub and `grep -ni trailing` matched nothing.
#           The BEHAVIOURS were correct; the PINNING CLAIM was not -- which is
#           the R-30 class (a comment is a claim, held to the code standard).
#           The fix is to make the claim true rather than to narrow it.
echo "CASE 19: symlinks and newline handling match the \`cat\` form byte-for-byte"
NL_DIR="$(o7_mktemp_d)"
ln -s "$PWD/$RETAINED_JSON" "$NL_DIR/link.json"
OUT_LINK="$(bash scripts/report.sh "$NL_DIR/link.json" 2>&1)"; RC_LINK=$?
[ "$RC_LINK" -eq 0 ]
check "a SYMLINK to a regular file is accepted (got $RC_LINK)" $?
OUT_DIRECT="$(bash scripts/report.sh "$RETAINED_JSON" 2>&1)"
[ "$OUT_LINK" = "$OUT_DIRECT" ]
check "the SYMLINK renders byte-identically to the file it points at" $?
# SELF-PROOF: it really is a symlink, not a copy.
[ -L "$NL_DIR/link.json" ]
check "SELF-PROOF: the fixture is genuinely a symbolic link" $?

# CLAUSE 4. `$(cat f)` strips ALL trailing newlines; the read loop must agree,
# and must also keep a FINAL UNTERMINATED LINE (the `|| [ -n "$_line" ]` tail).
printf '%s' "$(cat "$RETAINED_JSON")" > "$NL_DIR/no_nl.json"          # no trailing \n
printf '%s\n\n\n' "$(cat "$RETAINED_JSON")" > "$NL_DIR/many_nl.json"  # three of them
OUT_NONL="$(bash scripts/report.sh "$NL_DIR/no_nl.json" 2>&1)"
OUT_MANY="$(bash scripts/report.sh "$NL_DIR/many_nl.json" 2>&1)"
[ "$OUT_NONL" = "$OUT_DIRECT" ]
check "a file with NO trailing newline renders identically (final line kept)" $?
[ "$OUT_MANY" = "$OUT_DIRECT" ]
check "a file with THREE trailing newlines renders identically (all stripped)" $?
# SELF-PROOF: the three fixtures really do differ on the axis under test --
# otherwise both assertions above are tautologies (R-30: per-axis distinctness).
[ "$(wc -c < "$NL_DIR/no_nl.json")" -lt "$(wc -c < "$RETAINED_JSON")" ] \
  && [ "$(wc -c < "$NL_DIR/many_nl.json")" -gt "$(wc -c < "$RETAINED_JSON")" ]
check "SELF-PROOF: the three fixtures differ in BYTE COUNT on the newline axis" $?

# ROUND-10 FINDING 1. The two render comparisons above CANNOT SEE CLAUSE 4:
# the script renders with `echo "$INPUT" | jq ...`, and jq ignores trailing
# whitespace, so DELETING the strip loop outright left this suite at 100
# passed / 0 failed and test_m08_output at 57/0. The byte-count self-proof
# above proves the FIXTURES differ, which is a sibling-proof (round-8 F7's
# shape), not sensitivity to the code under test. Observe the slurped bytes
# directly instead, by evaluating the SHIPPED function rather than a copy of
# it -- a copy would pin the test's own text and drift silently.
# ROUND-11 FINDING 3: the extraction used to be `eval "$(awk ...)"` with the
# self-proof AFTER it, so a miss took the whole suite down instead of failing
# one case -- measured by reformatting the shipped definition to the legal
# spelling `slurp_stdin ()  {`, which the awk anchor does not match: the
# self-proof FAILed and then the next line died with "INPUT: unbound variable",
# no summary line printed and CASE 20 never ran. Fail-closed is right; failing
# closed with no diagnosis is not. Capture first, prove, then gate -- and widen
# the anchor to the spellings bash actually accepts.
_EXTRACT="$(awk '/^slurp_stdin[[:space:]]*\([[:space:]]*\)[[:space:]]*\{/,/^\}/' scripts/report.sh)"
[ -n "$_EXTRACT" ] && eval "$_EXTRACT"
if declare -F slurp_stdin >/dev/null; then
  check "SELF-PROOF: slurp_stdin was extracted from the SHIPPED scripts/report.sh" 0
  slurp_stdin < "$NL_DIR/many_nl.json"
  INPUT_MANY="$INPUT"
  [ "$INPUT_MANY" = "$(cat "$NL_DIR/many_nl.json")" ]
  check "CLAUSE 4: the slurped bytes equal \`\$(cat ...)\` on THREE trailing newlines" $?
# SELF-PROOF that the assertion above is not vacuous: the function must return
# STRICTLY FEWER bytes than the file holds, so an unstripped INPUT fails it.
  [ "$(printf '%s' "$INPUT_MANY" | wc -c)" -lt "$(wc -c < "$NL_DIR/many_nl.json")" ]
  check "SELF-PROOF: the strip is OBSERVABLE (slurped bytes < file bytes)" $?
  slurp_stdin < "$NL_DIR/no_nl.json"
  [ "$INPUT" = "$(cat "$NL_DIR/no_nl.json")" ]
  check "CLAUSE 4: a FINAL UNTERMINATED LINE survives the slurp" $?
else
  # SKIPPED-AS-FAILURE, never skipped-as-silence: an extraction that finds
  # nothing must read as a RED suite, because the three assertions it guards
  # are the only pins clause 4 has.
  check "SELF-PROOF SKIPPED-AS-FAILURE: slurp_stdin could not be extracted -- clause 4 is UNPINNED" 1
fi
rm -rf "$NL_DIR"

echo
# CASE 20 — THE MALFORMED BANNER MUST NOT CONTRADICT THE LINES BENEATH IT.
#           ROUND-9 FINDING 3. `shape_banner` was factored so the sibling key
#           could not drift from the primary (rounds 2 and 3 both caught drift
#           there) -- but ONE message for TWO call sites made it FALSE at one of
#           them. Measured on tests/data/retained_scalar_explicit_terraform_output.json:
#           "Cannot list retained levels." was printed FOUR LINES ABOVE a
#           complete, correctly rendered list of retained levels, because only
#           the EXPLICIT subset was malformed; the primary list was fine.
#           Factoring out the duplication is right; flattening a real difference
#           into it is not.
echo "CASE 20: a malformed SIBLING key does not claim the level list is unavailable"
SIB_FIXTURE=tests/data/retained_scalar_explicit_terraform_output.json
OUT_SIB="$(bash scripts/report.sh "$SIB_FIXTURE" 2>&1)"; RC_SIB=$?
[ "$RC_SIB" -eq 0 ]
check "a malformed SIBLING key still exits 0 (got $RC_SIB)" $?
# SELF-PROOF: this fixture really does malform the SIBLING and not the primary.
grep -qF 'RETAINED (unexpected shape) — `retained_resources_explicit`' <<< "$OUT_SIB"
check "SELF-PROOF: the banner names the SIBLING key, not the primary" $?
BLOCK_SIB="$(retained_section "$(after_json "$OUT_SIB")")"
grep -qE '^ *bastion +unknown' <<< "$BLOCK_SIB"
check "SELF-PROOF: a complete level list IS rendered beneath that banner" $?
# THE ASSERTION ITSELF: given the list is right there, the banner must not say
# it cannot be listed.
grep -q 'Cannot list retained levels' <<< "$OUT_SIB"
[ $? -ne 0 ]
check "the sibling banner does NOT claim 'Cannot list retained levels'" $?
# ... while the PRIMARY-key banner, where the claim is true, must keep saying it.
OUT_PRI="$(bash scripts/report.sh tests/data/retained_scalar_terraform_output.json 2>&1)"
grep -q 'Cannot list retained levels' <<< "$OUT_PRI"
check "the PRIMARY banner still says it, because there the levels really are unlistable" $?
grep -qE "$P_BASTION_ANY" <<< "$OUT_PRI"
[ $? -ne 0 ]
check "SELF-PROOF: the primary-malformed render really has no level list" $?

# ---------------------------------------------------------------------------
# ROUND-13 FINDING 1 (the only `high` of that round, and the only one of the
# twelve prior rounds' 84 findings that reached the OPERATOR rather than the
# record): THE SECTION FIRES ON BOTH SHIPPED INPUTS AND ASSERTED, AS FACT,
# SOMETHING THAT IS FALSE THERE.
#
# `enabled: false` resolves to create:false / delete:false, which
# lifecycle.tf's `intent = (` ternary inside `lifecycle_resolved` names intent
# "retain" and its `retained_levels` local builds the list (anchor text, not a
# line cite: E-2 inserted `retained_levels_deployed` and shifted both) --
# so `retained_resources` is NOT
# the rare list the wording assumed. DERIVED, not estimated:
# inputs/input.example.yaml retains egress and dnsResolver, and
# inputs/input.minimal.yaml retains egress, bastion, access and dnsResolver.
# Both are SHIPPED inputs, so the section renders on an ordinary run.
#
# The header said those levels were "still running in Azure", "no longer
# managed by Terraform" and keeping "BILLING". That is true only AFTER
# `task retain` has removed an ALREADY-DEPLOYED level from state. For a level
# that was never created, nothing is running and nothing is billing --
# the "IT DOES NOT RETAIN" note in inputs/input.example.yaml says exactly that,
# in terms: "`enabled: false` gives the module `count = 0`, and `count = 0`
# plans a DESTROY." So the report contradicted the config contract it reports on.
#
# This is the round-5-F6 / round-8-F4 / round-10-F4 class (a sentence
# falsified by the code beneath it) with the blast radius inverted: those were
# comments, this was stdout. The fix does NOT need E-1/E-2 -- it is a scoping
# fix. The section reports the CONFIG'S INTENT and makes the
# deployed/never-deployed split explicit, instead of asserting a state of
# Azure it cannot read.
# CASE 22 — the section reports INTENT; it does not assert the levels are alive.
echo "CASE 22: the RETAINED header reports intent, not an unverifiable fact about Azure"

# SELF-PROOF, DERIVED FROM THE SHIPPED INPUT RATHER THAN RETYPED: at least one
# level in inputs/input.example.yaml reaches retain through a bare
# `enabled: false` with no `lifecycle` block. If this ever returns empty the
# finding's premise has changed and the assertions below must be re-argued,
# so it is a hard failure and not a skip.
# ROUND-15 FINDING 2: this was the same `^  enabled: false` awk proxy the n09
# oracle used, and it is wrong in both directions -- blind to a retaining
# `lifecycle` block, and counting `enabled:false` + `delete:true`, which is
# DECOMMISSION. tests/derive_retained.py implements the real precedence from
# `local._lifecycle_pairs` and carries its own --selftest.
python3 tests/derive_retained.py --selftest >/dev/null 2>&1
check "SELF-PROOF: tests/derive_retained.py passes its own selftest" $?
# ROUND-16 FINDING 10: the comment above says this derives that at least one
# level reaches retain through a BARE `enabled: false` with NO `lifecycle`
# block, and the assertion was only `[ -n ... ]` over `--names`, which an
# all-EXPLICIT set satisfies. The default mode already emits the
# implied/explicit column, so assert on the thing the comment claims.
SHIPPED_RETAINS="$(python3 tests/derive_retained.py --names inputs/input.example.yaml)"
SHIPPED_IMPLIED="$(python3 tests/derive_retained.py inputs/input.example.yaml | grep -c 'implied$' || true)"
[ "${SHIPPED_IMPLIED:-0}" -ge 1 ]
check "SELF-PROOF: at least one shipped level retains IMPLICITLY (no lifecycle block)" $?
[ -n "$SHIPPED_RETAINS" ]
check "SELF-PROOF: the SHIPPED inputs/input.example.yaml does reach retain (derived, not retyped)" $?

# ANCHORED ON THE `echo` THAT EMITS IT, NOT ON THE FIRST OCCURRENCE OF THE
# WORDS. The old form, `grep -oE 'RETAINED RESOURCES[^"]*'`, matched the
# FIRST line in scripts/report.sh containing that phrase -- which, the moment
# round 20 added a COMMENT mentioning "the entire `RETAINED RESOURCES`
# section", became the comment rather than the header. Measured: n09 went
# 197/1 with the diagnostic "expected [RETAINED RESOURCES` section missing
# -- clause 2 and clause 3 together, and]". An oracle that reads prose it was
# never meant to read is one comment away from failing on correct bytes, and
# this one failed on a correct guide. The emitted line is what matters, so
# the extraction keys on `echo "` and strips it.
# LINE-ANCHORED, AND SELF-PROVEN NON-TRIVIAL. ROUND-21 FINDING 3.
# Round 20 re-anchored this on `echo "` after a comment shadowed the header
# and a CORRECT guide scored 197/1. That fix made the failure direction
# WORSE, not better: `grep -oE 'echo "RETAINED RESOURCES[^"]*'` still has no
# LINE anchor, so a comment merely CONTAINING `echo "RETAINED RESOURCES"`
# matches, wins on `head -1`, and the oracle collapses to the bare phrase
# `RETAINED RESOURCES` -- which matches almost any header. MEASURED: with
# such a comment present, rewording the real header to "levels still running
# in Azure" left CASE 22's round-13 F1 pin fully defeated.
# "One comment away from failing on correct bytes" became "one comment away
# from PASSING on wrong bytes". A vacuous oracle is worse than a brittle one,
# because the brittle one tells you.
# Two changes, because the anchor alone would not have caught this class:
# the match must start the line, AND the extracted header must be LONGER
# than the bare phrase, which is what makes a collapsed extraction loud.
HDR_22="$(grep -oE '^[[:space:]]*echo "RETAINED RESOURCES[^"]*' scripts/report.sh | sed -n '1p' | sed 's/^[[:space:]]*echo "//')"
[ -n "$HDR_22" ]
check "SELF-PROOF: a RETAINED header was extracted from the SHIPPED scripts/report.sh" $?
# ...AND THAT IT IS NOT THE BARE PHRASE. Round-21 F3: a comment could make
# the extraction collapse to `RETAINED RESOURCES`, which matches almost any
# header and makes every assertion below near-vacuous.
[ "$HDR_22" != "RETAINED RESOURCES" ] && [ "${#HDR_22}" -gt 25 ]
check "SELF-PROOF: the extracted header is the FULL line, not the bare phrase (${#HDR_22} chars)" $?

# THE ASSERTION. The header is the line an operator reads first and the one
# that was false.
grep -qi "$P_STILL_RUNNING" <<< "$HDR_22"
[ $? -ne 0 ]
check "the header does NOT assert the levels are still running in Azure" $?

SEC_22="$(bash scripts/report.sh tests/data/retained_terraform_output.json 2>/dev/null \
          | awk '/^RETAINED RESOURCES/{f=1} f')"
[ -n "$SEC_22" ]
check "SELF-PROOF: a RETAINED section was rendered to assert against" $?

# The never-deployed case must be named IN THE SECTION, not left to the guide:
# the report is what the operator sees, and §8a is what they do not open.
# WHITESPACE-COLLAPSED, BECAUSE THE SECTION IS HARD-WRAPPED AND grep IS
# LINE-BASED. This assertion was written against a render where "never
# deployed" happened to land on one line; round-14 F8's rewording moved the
# wrap and the assertion went RED on a document that says exactly what it
# demands. A line-based match on wrapped prose tests the WRAP, not the claim
# -- the same mistake tests/test_n09_guide.sh records at its `collapse_ws`
# helper, met again here.
SEC_22_FLAT="$(tr '\n' ' ' <<< "$SEC_22" | tr -s ' ')"
grep -qiE 'never deployed|was ever deployed|is deployed' <<< "$SEC_22_FLAT"
check "the section names the never-deployed case explicitly" $?

# ...and the two things R-8 actually requires must SURVIVE the rewording. A
# scoping fix that quietly dropped the cost warning would trade one defect for
# another, which is how round-11's probe-before-directory regression happened.
grep -qiE 'billing|costing' <<< "$SEC_22"
check "the section still names COST as the harm (PRD R-8)" $?
grep -q 'task retain' <<< "$SEC_22"
check "the section still points at \`task retain\` as the mechanism" $?
grep -q 'RETAIN WAS' <<< "$SEC_22"
check "the section still carries the RETAIN WAS column" $?
# ROUND-15 FINDING 7 -- THE SECTION MUST NOT CLAIM TO READ THE CONFIG.
# It said "This reads the CONFIG, not Azure", which is true of the plan-time
# advisory and false here: this section is rendered from `terraform output
# -json`, i.e. STATE at the last apply. The sentence was carried from a
# surface where it holds to one where it does not -- round-14 F1's class,
# found two rounds later -- and the "Reflects the LAST APPLY" footer
# contradicted it inside the same section. Both halves pinned.
grep -qF "$P_READS_CONFIG" <<< "$SEC_22"
[ $? -ne 0 ]
check "the section does NOT claim to read the CONFIG rather than state" $?
grep -qi 'LAST APPLY' <<< "$SEC_22_FLAT"
check "the section says what it DOES read: the last apply" $?

# ---------------------------------------------------------------------------
# ROUND-13 FINDING 6 -- A TENTH INPUT SHAPE, OUTSIDE THE ENUMERATED NINE:
# THE EMPTY-STRING ARGUMENT, AND ITS FAILURE MODE IS A HANG.
# The dispatch was `[ "${1:-}" != "" ]`, which cannot tell "no argument" from
# "an argument that is the empty string". `bash scripts/report.sh ""` fell
# into the STDIN branch and blocked forever on whatever fd 0 happened to be --
# MEASURED at rc 124 under `timeout 8` with `</dev/zero`. `cat ""` exits 1
# (ROUND-16 FINDING 7: that `8` had become a `30`, because round 15's blanket
# `sed` raising the live bounds also rewrote a sentence DESCRIBING A PAST
# MEASUREMENT. A mechanical edit cannot tell a live parameter from a recorded
# observation, and the two copies of this measurement in scripts/report.sh and
# tracker-status.md -- untouched by that sed -- are what caught it. Restored.)
# immediately ("No such file or directory"), so this also broke clause 1.
# A hang is the worst form of the clause-2 failure: no output, no status, and
# nothing in a log to read afterwards -- the exact shape the WAIT-ON-THE-
# ARTEFACT rule exists for. Not reachable from scripts/output.sh:247 (a bare
# here-string, no argument), but the enumeration at the top of report.sh
# claimed to cover the argument branch and did not cover this.
# CASE 23 — an empty-string argument is rejected, not treated as "no argument".
echo "CASE 23: an EMPTY-STRING argument is rejected in report.sh's own voice"
EMPTY_ARG="$(timeout 30 bash scripts/report.sh "" </dev/zero 2>&1)"
EMPTY_RC=$?
[ "$EMPTY_RC" -ne 124 ]
check "an empty-string argument does not HANG (rc 124 is the timeout firing)" $?
[ "$EMPTY_RC" -ne 0 ]
check "an empty-string argument exits non-zero (clause 2)" $?
grep -q '^report: FAILED' <<< "$EMPTY_ARG"
check "an empty-string argument gets report.sh's own voice (clause 3)" $?
grep -qE "$P_EMPTYARG_LEAK" <<< "$EMPTY_ARG"
[ $? -ne 0 ]
check "an empty-string argument leaks no bash internals (clause 3)" $?
grep -qF '(no outputs)' <<< "$EMPTY_ARG"
[ $? -ne 0 ]
check "an empty-string argument renders no empty report body" $?
# THE MESSAGE ITSELF, NOT JUST THE RC -- AND THE REASON IS AN R-30 ANSWER (2)
# CAUGHT IN THE ACT. Deleting the empty-argument block while KEEPING the
# `$# -ge 1` dispatch scored 152/0: flow falls through to `[ ! -r "" ]`, which
# rejects too, so the block was an EQUIVALENT MUTANT with respect to every
# assertion above and would have been recorded as "proven" on the strength of
# a green suite it never touched. What it actually buys is the WORDING -- an
# operator who typed an empty variable reads "the file argument is empty"
# rather than `"" is missing or not readable`, which sends them looking for a
# file. So the wording is what gets pinned. (The DISPATCH is separately
# load-bearing: reverting it to `[ "${1:-}" != "" ]` scores 150/2.)
grep -q 'the file argument is empty' <<< "$EMPTY_ARG"
check "the message says the ARGUMENT IS EMPTY, not that a file is missing" $?

# ROUND-14 FINDING 6 -- AN ELEVENTH SHAPE, FOUND THE SAME WAY THE TENTH WAS:
# BY RUNNING THE SCRIPT, NOT BY RE-RUNNING THE DERIVATION.
# Extra arguments were SILENTLY DROPPED: `report.sh a.json /etc/hostname`
# rendered only `a.json` and exited 0, where `cat` concatenates both. That is
# clause 2's fail-silent in its quietest form -- the operator gets a
# plausible, complete-looking report built from a subset of what they asked
# for, with nothing to tell them so.
# THIS IS A DELIBERATE DIVERGENCE FROM `cat`, AND CLAUSE 1 NOW RECORDS IT.
# report.sh takes ONE `terraform output -json` document; concatenating two
# would produce a stream that is not valid JSON anyway, so matching `cat`'s
# BEHAVIOUR here would only move the failure to `jq` and strip report.sh's
# voice from it. Rejecting loudly is the better trade, and it is written down
# rather than assumed -- the two previous times this script diverged from
# `cat` without saying so became round-7 F1 and round-8 F2.
echo "CASE 23b: EXTRA arguments are rejected, not silently dropped"
EXTRA_ARG="$(timeout 30 bash scripts/report.sh tests/data/retained_terraform_output.json /etc/hostname 2>&1)"
EXTRA_RC=$?
[ "$EXTRA_RC" -ne 0 ]
check "a second argument exits non-zero rather than rendering the first (clause 2)" $?
grep -q '^report: FAILED' <<< "$EXTRA_ARG"
check "a second argument gets report.sh's own voice (clause 3)" $?
grep -q 'RETAINED RESOURCES' <<< "$EXTRA_ARG"
[ $? -ne 0 ]
check "a second argument renders NO report body, complete-looking or otherwise" $?
grep -qE 'line [0-9]+:|unbound variable' <<< "$EXTRA_ARG"
[ $? -ne 0 ]
check "a second argument leaks no bash internals (clause 3)" $?
# SELF-PROOF OF THE DIVERGENCE ITSELF: `cat` ACCEPTS both paths. This is the
# one guard in this script that does NOT match `cat`'s verdict, so the proof
# that it diverges is part of the record rather than a footnote.
cat tests/data/retained_terraform_output.json /etc/hostname >/dev/null 2>&1
check "SELF-PROOF: \`cat\` accepts both paths, so this guard is a RECORDED divergence" $?
# ...and ONE argument must still work, which is the regression this could cause.
ONE_ARG="$(timeout 30 bash scripts/report.sh tests/data/retained_terraform_output.json 2>&1)"
grep -q 'RETAINED RESOURCES' <<< "$ONE_ARG"
check "SELF-PROOF: a single argument still renders the report" $?
# SELF-PROOF: `cat ""` rejects it too, so clause 1 (match cat's VERDICT) is
# satisfied rather than broken by this guard.
cat "" >/dev/null 2>&1
[ $? -ne 0 ]
check "SELF-PROOF: \`cat \"\"\` also exits non-zero, so clause 1 still holds" $?
# ...and the NO-ARGUMENT form must still reach stdin. This is the regression
# the fix could cause: dispatching on \`$# -ge 1\` is only correct if a bare
# invocation still slurps.
NOARG_OUT="$(printf '%s' '{"a":{"value":"b"}}' | timeout 30 bash scripts/report.sh 2>&1)"
grep -q '^report: FAILED' <<< "$NOARG_OUT"
[ $? -ne 0 ]
check "SELF-PROOF: a bare invocation still reads stdin and does not fail" $?

# ---------------------------------------------------------------------------
# ROUND-14 FINDING 1 -- ROUND 13 FIXED THE INSTANCE AND LEFT THE CLASS.
# R-8 has TWO surfaces. Round-13 F1 rescoped the REPORT's claim and never
# grepped for the same sentence elsewhere, so the advisory `check` -- which is
# printed on EVERY plan, not just after an apply -- kept asserting it verbatim:
# "RETAINED (left running in Azure, no longer managed by Terraform) ... they
# keep billing". `local.retained_levels_explicit` is keyed on BLOCK PRESENCE
# alone, so a level authoring `lifecycle: {create:false, delete:false}` and
# never deployed gets that warning. Same defect, louder surface.
# CLAUDE.md's R-30 says it in one line -- "when correcting a false claim, GREP
# FOR IT; the same sentence is usually copy-pasted across code, tests and the
# tracker" -- and it was copy-pasted across validation.tf, outputs.tf (twice),
# end-user-guide.md (twice) and tests/retained.tftest.hcl (twice).
# CASE 24 — the PLAN-TIME advisory is scoped the same way the report is.
echo "CASE 24: the plan-time advisory does not assert the levels are alive either"
# ANCHORED ON `advisory (PRD R-8)`, WHICH IS STABLE, NOT ON THE SENTENCE
# UNDER CORRECTION. tests/test_n09_guide.sh extracted this same message with
# `grep -F 'RETAINED (left running'` -- an oracle keyed on the very words this
# case exists to delete, which would have gone VACUOUS the moment the fix
# landed instead of failing. Re-anchored there too.
ADVISORY="$(sed -n 's/^ *error_message *= *"\(.*\)"$/\1/p' validation.tf \
            | grep -F 'advisory (PRD R-8)' | sed -n '1p')"
[ -n "$ADVISORY" ]
check "SELF-PROOF: the advisory was extracted from the SHIPPED validation.tf" $?
grep -qi "$P_LEFT_RUNNING" <<< "$ADVISORY"
[ $? -ne 0 ]
check "the advisory does NOT assert the levels are left running in Azure" $?
grep -qiE 'never deployed|if .*deployed|were deployed' <<< "$ADVISORY"
check "the advisory names the deployed/never-deployed split" $?
grep -qiE 'billing|costing' <<< "$ADVISORY"
check "the advisory still names COST as the harm (PRD R-8)" $?
grep -q 'task retain' <<< "$ADVISORY"
check "the advisory still points at \`task retain\`" $?
grep -qi 'never blocks a plan' <<< "$ADVISORY"
check "the advisory still says it never blocks a plan" $?
# THE CLASS, NOT THE INSTANCE: no SHIPPED file may carry the retired sentence.
# `tracker-status.md` and this suite are excluded because both QUOTE it in
# order to record that it was wrong -- which is the distinction round-13 F1
# failed to draw when it fixed one file and declared the sentence gone.
# THE SWEEP SCANS EVERY TRACKED FILE, NOT A PRIVILEGED SET OF EXTENSIONS.
# ROUND-15 FINDING 1 MEASURED THREE ESCAPES FROM THE FIRST VERSION, EACH
# SCORING A FULL GREEN -- which is the finding this sweep was written to
# close, reappearing inside the sweep itself:
#   (a) `--include='*.tf' '*.hcl' '*.md' '*.sh'` privileged four extensions.
#       The sentence planted in `Taskfile.yml`'s `desc:` -- printed by
#       `task --list` -- passed, and so would a `.rego` `msg`, a `.cue`
#       string, or `inputs/*.yaml`, whose comments this item cites as
#       authority. `git ls-files` has no such blind spot, and it excludes the
#       gitignored `claude-chat-memory.md` for free.
#   (b) `^\s*#` is a comment heuristic that is WRONG FOR MARKDOWN, where a
#       leading `#` is a HEADING -- the most operator-facing prose there is.
#       `# NOTE: retained levels are left running in Azure...` inserted into
#       guide §8a passed. The rule is now file-type-aware: in `.md` there is
#       no comment form, so every occurrence counts.
#   (c) `grep -v 'tracker-status.md'` matched LINE CONTENT, not the filename,
#       so guide prose that merely MENTIONS `tracker-status.md` excused
#       itself. That is the self-match trap this row records meeting at
#       round-12 F5, round-13 F5 and round-14 F5 -- a fourth time, in the
#       sweep written to close a class. Exclusions are now anchored on the
#       FILENAME FIELD.
# tests/mutate_o07.py IS EXCLUDED BY NAME, AND HOW THAT WAS LEARNED IS THE
# POINT. It holds the retired sentence as a MUTATION STRING -- it is the file
# that PROVES the sentence is caught, by putting it back and watching the
# suite go red. The sweep's universe is `git ls-files`, so the file was
# invisible to it until the moment it was STAGED... which happened AFTER the
# local test runs and BEFORE the gate. Five green local runs, then
# `o07_gates19` failed at 181/1 on a defect that had been deterministic all
# along. THE RULE "run the mutation sweep last, after every edit" IS NOT
# ENOUGH: `git add` is itself an edit as far as any `git ls-files`-scoped
# assertion is concerned, so the suite must be re-run AFTER staging and
# BEFORE launching the gate.
# WHAT THE COMMENT EXCLUSION IS FOR, AND IT IS A DISTINCTION RATHER THAN A
# LOOPHOLE: scripts/report.sh, validation.tf and outputs.tf each quote the
# retired sentence in a comment that records it was wrong, and deleting those
# would delete the history that explains the fix. What must not survive is the
# sentence in an EMITTED string -- an `echo`, an `error_message`, a
# `description`, a task `desc:`, or guide prose.
# ROUND-16 FINDING 2 -- THE FOURTH ESCAPE WAS *CASE*. This grep carried no
# `-i`, while the two assertions a dozen lines above it do. Measured by
# planting and reverting: `Left running in Azure, no longer managed by
# Terraform.` appended to end-user-guide.md passed the sweep, and so did
# `left running in azure`. The CLASS assertion was strictly weaker than the
# INSTANCE assertions it generalises -- which is this item's signature defect
# in its fifth consecutive round, now inside the sweep written to close it.
# ROUND-16 FINDING 3 -- AND IT FAILED OPEN. `STALE_HITS` empty means PASS, so
# with `git` off PATH, or a tree consumed without `.git`, or a future awk edit
# that swallows every row, the whole class assertion silently becomes a no-op.
# Every other load-bearing claim in this file carries a SELF-PROOF; this one
# did not. The two below are that proof: the universe must be non-empty, and
# the raw grep must SEE a known positive before the exclusions run.
GIT_UNIVERSE="$(git ls-files | wc -l)"
[ "$GIT_UNIVERSE" -gt 0 ]
check "SELF-PROOF: the sweep's universe is non-empty ($GIT_UNIVERSE tracked files)" $?
RAW_HITS="$(git ls-files -z \
  | xargs -0 grep -inH 'left running in Azure\|still running in Azure' 2>/dev/null || true)"
grep -q 'tests/mutate_o07.py' <<< "$RAW_HITS"
check "SELF-PROOF: the raw grep SEES a known positive, so an empty result means clean" $?
STALE_HITS="$(git ls-files -z \
  | xargs -0 grep -inH 'left running in Azure\|still running in Azure' 2>/dev/null \
  | awk -F: '
      { f = $1; rest = $0; sub(/^[^:]*:[0-9]+:/, "", rest) }
      f == "tracker-status.md"             { next }   # quotes it to record it
      f == "tests/test_o07_retained.sh"    { next }   # this file, likewise
      f == "tests/mutate_o07.py"           { next }   # quotes it to RESTORE it as a mutant
      f ~ /\.md$/                          { print; next }
      rest ~ /^[ \t]*(#|\/\/)/             { next }   # a comment recording the history
      { print }
    ' || true)"
[ -z "$STALE_HITS" ]
check "NO tracked file emits the retired 'running in Azure' sentence" $?
[ -n "$STALE_HITS" ] && echo "    still carrying it: $STALE_HITS"

# ---------------------------------------------------------------------------
# ROUND-15 FINDING 5 -- A TWELFTH SHAPE, AND IT IS CLAUSE 2'S OWN FAILURE MODE.
# An EMPTY input rendered `(no outputs)` at rc 0 on BOTH branches. An empty
# document is not `{}`: a truncated or failed `terraform output -json >
# out.json` produced a report indistinguishable from "this state has no
# outputs", on the one surface R-8 exists to make loud.
# THE FILE'S OWN PRECEDENT WAS ALREADY AGAINST ACCEPTING IT -- the round-11
# note on the stdin branch rules that `cat 0>/dev/null` "is also empty at rc 0
# ... Clause 2 governs here, and it says reject loudly rather than render an
# empty report." That reasoning was applied to a write-only fd and not to the
# empty document it equally describes: the same instance-not-class defect
# rounds 13, 14 and 15 all found elsewhere.
# `{}` IS DIFFERENT AND MUST STILL RENDER. It is a real, ordinary state -- a
# config with no outputs -- and `scripts/output.sh` says so where it prints
# `(no outputs)`. Rejecting it
# would break `task output` on a valid empty state, so both halves are pinned
# here.
# CASE 25 — an EMPTY document is rejected; `{}` is not.
echo "CASE 25: an EMPTY document is rejected, while {} still renders"
E25_DIR="$(o7_mktemp_d)"; : > "$E25_DIR/empty.json"
OUT_E25_ARG="$(bash scripts/report.sh "$E25_DIR/empty.json" 2>&1)"; RC_E25_ARG=$?
[ "$RC_E25_ARG" -ne 0 ]
check "an empty document as an ARGUMENT exits non-zero (clause 2)" $?
grep -q '^report: FAILED' <<< "$OUT_E25_ARG"
check "an empty ARGUMENT document gets report.sh's own voice (clause 3)" $?
grep -qF '(no outputs)' <<< "$OUT_E25_ARG"
[ $? -ne 0 ]
check "an empty ARGUMENT document does NOT render (no outputs)" $?
# THE STDIN BRANCH, which is the one scripts/output.sh:247 actually uses.
OUT_E25_IN="$(printf '' | bash scripts/report.sh 2>&1)"; RC_E25_IN=$?
[ "$RC_E25_IN" -ne 0 ]
check "an empty document on STDIN exits non-zero (clause 2)" $?
grep -qF '(no outputs)' <<< "$OUT_E25_IN"
[ $? -ne 0 ]
check "an empty STDIN document does NOT render (no outputs)" $?
# ROUND-16 FINDING 8: this arm had NO positive-voice assertion -- the
# twelfth shape's message was pinned on the argument branch only, while
# scripts/output.sh:247 feeds this script on STDIN. The branch that ships was
# the branch left unpinned.
grep -q '^report: FAILED' <<< "$OUT_E25_IN"
check "an empty STDIN document gets report.sh's own voice, anchored (clause 3)" $?
grep -q 'the document is empty' <<< "$OUT_E25_IN"
check "an empty STDIN document gets the EMPTY-DOCUMENT message specifically" $?
grep -qE 'line [0-9]+:|unbound variable' <<< "$OUT_E25_IN"
[ $? -ne 0 ]
check "an empty STDIN document leaks no bash internals (clause 3)" $?
# ...AND THE REGRESSION THIS COULD CAUSE: `{}` is a valid, ordinary state.
OUT_E25_BRACE="$(printf '{}' | bash scripts/report.sh 2>&1)"; RC_E25_BRACE=$?
[ "$RC_E25_BRACE" -eq 0 ]
check "SELF-PROOF: \`{}\` still exits 0 -- a state with no outputs is not an error" $?
grep -qF '(no outputs)' <<< "$OUT_E25_BRACE"
check "SELF-PROOF: \`{}\` still renders (no outputs)" $?
# SELF-PROOF OF THE DIVERGENCE: `cat` prints nothing at rc 0 for an empty
# file, so this is the SECOND recorded divergence from `cat` (the first is
# CASE 23b's extra-argument rejection). Clause 1 records both.
cat "$E25_DIR/empty.json" >/dev/null 2>&1
check "SELF-PROOF: \`cat\` accepts an empty file, so this guard is a RECORDED divergence" $?
rm -rf "$E25_DIR"

# ---------------------------------------------------------------------------
# ROUND-16 FINDING 5 -- A THIRTEENTH SHAPE, AND IT IS THE TWELFTH'S TWIN.
# `printf '[]' | report.sh` rendered `(no outputs)` AT rc 0. Every other
# non-object exits 5 loudly (measured: `null`, `5`, `"hi"` and `[1,2]` all
# exit 5), so the empty ARRAY was the one top-level shape that slipped through
# `read_list_output`'s `type == "object" and has($k)` and came out as
# "absent" -- the same fail-silent the empty document had, on the same
# surface, caught one round later.
# `terraform output -json` ALWAYS emits an object (scripts/output.sh:158 says
# so and rejects anything else BEFORE report.sh sees it), so an array here
# means the document did not come from where this script assumes. That is
# worth a sentence, not a shrug.
echo "CASE 25b: a top-level JSON ARRAY is rejected, not rendered as (no outputs)"
OUT_ARR="$(printf '[]' | bash scripts/report.sh 2>&1)"; RC_ARR=$?
[ "$RC_ARR" -ne 0 ]
check "an empty ARRAY document exits non-zero (clause 2)" $?
grep -q '^report: FAILED' <<< "$OUT_ARR"
check "an empty ARRAY document gets report.sh's own voice, anchored (clause 3)" $?
grep -qF '(no outputs)' <<< "$OUT_ARR"
[ $? -ne 0 ]
check "an empty ARRAY document does NOT render (no outputs)" $?
# A NON-EMPTY array too -- it exited 5 before, which is a jq crash, not a
# verdict. CASE 23b's lesson: the script's own voice, not a dependency's.
OUT_ARR2="$(printf '[1,2]' | bash scripts/report.sh 2>&1)"; RC_ARR2=$?
[ "$RC_ARR2" -ne 0 ]
check "a non-empty ARRAY document exits non-zero" $?
grep -q '^report: FAILED' <<< "$OUT_ARR2"
check "a non-empty ARRAY document gets report.sh's own voice, not a jq crash" $?
# ...and the regression this could cause, again: `{}` is an OBJECT.
OUT_OBJ="$(printf '{}' | bash scripts/report.sh 2>&1)"; RC_OBJ=$?
[ "$RC_OBJ" -eq 0 ]
check "SELF-PROOF: \`{}\` is an object and still exits 0" $?
grep -qF '(no outputs)' <<< "$OUT_OBJ"
check "SELF-PROOF: \`{}\` still renders (no outputs)" $?
# ROUND-17 FINDING 6 -- THE ARM AN OPERATOR ACTUALLY REACHES WAS UNPINNED AND
# UNGRAMMATICAL. CASE 25b pinned the ARRAY arm, whose type string comes from
# `jq`; the TRUNCATED-document arm takes the fallback literal, and the
# sentence read "the document is a not JSON, not a JSON object." A truncated
# document is what a failed or interrupted `terraform output -json > out.json`
# leaves behind -- the likeliest way anyone meets this guard at all -- so it
# is the arm whose wording matters most and the one nothing asserted.
OUT_TRUNC="$(printf '%s' '{"a":{"value":"b"}' | bash scripts/report.sh 2>&1)"; RC_TRUNC=$?
[ "$RC_TRUNC" -ne 0 ]
check "a TRUNCATED document exits non-zero" $?
grep -q '^report: FAILED' <<< "$OUT_TRUNC"
check "a TRUNCATED document gets report.sh's own voice, anchored" $?
grep -q "$P_GARBLED_JSON" <<< "$OUT_TRUNC"
[ $? -ne 0 ]
check "a TRUNCATED document does NOT say 'is a not JSON'" $?
grep -qi 'not valid JSON' <<< "$OUT_TRUNC"
check "a TRUNCATED document says the document is not valid JSON" $?

# ---------------------------------------------------------------------------
# ROUND-18 FINDING 2 -- A FOURTEENTH SHAPE, AND THE WORST ONE IN THIS ITEM:
# A CONFIDENTLY WRONG REPORT AT rc 0.
# A CONCATENATED MULTI-DOCUMENT stream passes `jq -e 'type == "object"'`,
# because jq evaluates the filter per document and prints `true true` at
# rc 0. Measured on the shipped bytes before this guard:
#
#   $ { cat tests/data/retained_terraform_output.json; echo '{}'; } \
#       | bash scripts/report.sh
#     LEVEL   RETAIN WAS
#     absent  deliberate (a lifecycle block was authored) -- ...
#   RC=0
#
# The REAL retains (bastion, egress) are DROPPED and a level literally named
# `absent` is reported as deliberately retained. Cause: `read_list_output`
# emits one shape line PER DOCUMENT, so `shape_of` takes `array` from the
# first (bypassing the shape banner) and `rest_of` returns the SECOND
# document's shape word as a list element.
# EVERY OTHER SHAPE IN THIS FILE FAILS LOUDLY OR RENDERS NOTHING. This one
# renders a plausible, complete-looking report that is false -- the one
# outcome clause 2 cannot tolerate, on the surface R-8 exists to make loud.
# It is reachable on BOTH paths: `report.sh twodocs.json` does it too, so the
# round-14 F6 `$# -gt 1` guard does not cover it. That guard counted
# ARGUMENTS while the identical CONTENT went unguarded, for a reason
# round-18 F3 measured false.
# CASE 25c -- a multi-document stream is rejected; one document still renders.
echo "CASE 25c: a CONCATENATED multi-document stream is rejected, not fabricated into a report"
MD_IN="$({ cat "$RETAINED_JSON"; echo '{}'; } | bash scripts/report.sh 2>&1)"; RC_MD=$?
[ "$RC_MD" -ne 0 ]
check "a multi-document STDIN stream exits non-zero (clause 2)" $?
grep -q '^report: FAILED' <<< "$MD_IN"
check "a multi-document STDIN stream gets report.sh's own voice, anchored" $?
grep -qE "$P_ABSENT_ROW" <<< "$MD_IN"
[ $? -ne 0 ]
check "a multi-document STDIN stream does NOT fabricate a level named 'absent'" $?
grep -q 'RETAIN WAS' <<< "$MD_IN"
[ $? -ne 0 ]
check "a multi-document STDIN stream renders NO table at all" $?
# THE ARGUMENT PATH, which the `$# -gt 1` guard does not reach: ONE file
# holding TWO documents.
MD_DIR="$(o7_mktemp_d)"; { cat "$RETAINED_JSON"; echo '{}'; } > "$MD_DIR/two.json"
MD_ARG="$(bash scripts/report.sh "$MD_DIR/two.json" 2>&1)"; RC_MD_ARG=$?
[ "$RC_MD_ARG" -ne 0 ]
check "ONE file holding TWO documents exits non-zero" $?
grep -qE "$P_ABSENT_ROW" <<< "$MD_ARG"
[ $? -ne 0 ]
check "ONE file holding TWO documents fabricates no level either" $?
# SELF-PROOF: the fixture really is multi-document, so this is not re-testing
# the malformed-JSON guard -- `jq -e type` ACCEPTS it at rc 0.
jq -e 'type == "object"' < "$MD_DIR/two.json" >/dev/null 2>&1
check "SELF-PROOF: \`jq -e 'type == \"object\"'\` ACCEPTS this stream, so guard 13 was blind to it" $?
# ...and the regressions this could cause: ONE object, and `{}`, must render.
MD_ONE="$(bash scripts/report.sh "$RETAINED_JSON" 2>&1)"
grep -qE '^ *bastion +deliberate' <<< "$(retained_section "$(after_json "$MD_ONE")")"
check "SELF-PROOF: a SINGLE document still renders its real levels" $?
MD_BRACE="$(printf '{}' | bash scripts/report.sh 2>&1)"; RC_MD_BRACE=$?
[ "$RC_MD_BRACE" -eq 0 ]
check "SELF-PROOF: \`{}\` still exits 0 under the multi-document guard" $?

# ---------------------------------------------------------------------------
# ROUND-19 FINDING 3 -- THE NEW GUARD'S DIAGNOSIS IS CONFIDENT AND WRONG WHEN
# `jq` IS MISSING, WHICH IS ROUND-18 F2's CLASS INSIDE ROUND-18 F2's FIX.
# The document-count guard runs `jq -s length ... || true`, and `|| true`
# swallows jq's 127 exactly as it swallows a parse error. Measured on the
# shipped bytes with a PATH holding everything BUT jq:
#   $ PATH=<no jq> bash scripts/report.sh tests/data/retained_terraform_output.json
#   report: FAILED — the document is not valid JSON.
#     A truncated document is what an interrupted `terraform output -json`
#     leaves behind. Re-run it, and check the command succeeded.
# The document is perfectly valid. The operator is sent to re-run Terraform
# when what they need is to install jq -- plausible, specific and false, the
# same shape as the fabricated report.
# scripts/output.sh:112 preflights jq, but this script's own Usage block
# advertises standalone invocation, so that preflight does not cover the path
# an operator is told they may take. Round-6 F1 already ruled an unguarded
# external a defect in this file.
# CASE 26 — a missing `jq` is diagnosed as a missing `jq`.
echo "CASE 26: a missing jq is named, not blamed on the document"
JQ_DIR="$(o7_mktemp_d)"
for _b in bash cat head sed column printf grep tr sort awk; do
  _r="$(command -v "$_b" 2>/dev/null)" && ln -sf "$_r" "$JQ_DIR/$_b"
done
OUT_NOJQ="$(PATH="$JQ_DIR" bash scripts/report.sh "$RETAINED_JSON" 2>&1)"; RC_NOJQ=$?
# SELF-PROOF: the stub PATH really has no jq, else this case proves nothing.
PATH="$JQ_DIR" command -v jq >/dev/null 2>&1
[ $? -ne 0 ]
check "SELF-PROOF: the stub PATH really has no \`jq\`" $?
[ "$RC_NOJQ" -ne 0 ]
check "a missing jq still exits non-zero" $?
grep -q '^report: FAILED' <<< "$OUT_NOJQ"
check "a missing jq gets report.sh's own voice, anchored" $?
grep -qi 'jq' <<< "$OUT_NOJQ"
check "a missing jq is NAMED in the message" $?
grep -q 'not valid JSON' <<< "$OUT_NOJQ"
[ $? -ne 0 ]
check "a missing jq is NOT blamed on the document being invalid" $?
# ...and the regression this could cause: a genuinely truncated document must
# STILL say so, with jq present.
OUT_TRUNC19="$(printf '%s' '{"a":{"value":"b"}' | bash scripts/report.sh 2>&1)"
grep -q 'not valid JSON' <<< "$OUT_TRUNC19"
check "SELF-PROOF: a truncated document still says 'not valid JSON' when jq IS present" $?

# ROUND-19 FINDING 6 -- WHITESPACE-ONLY INPUT GOT A CAUSE THAT CANNOT APPLY.
# A single space is not empty, so it slips past the `[ -z "$INPUT" ]` guard
# and reaches the count guard at count ZERO -- where it was told its blank
# file was "two concatenated documents ... appending to a file instead of
# overwriting it". Loud and rc 1, so small; but it is the same defect in
# miniature as the one the count guard exists to fix.
OUT_WS="$(printf ' ' | bash scripts/report.sh 2>&1)"; RC_WS=$?
[ "$RC_WS" -ne 0 ]
check "whitespace-only input exits non-zero" $?
grep -q '^report: FAILED' <<< "$OUT_WS"
check "whitespace-only input gets report.sh's own voice, anchored" $?
grep -qi 'no JSON document at all' <<< "$OUT_WS"
check "whitespace-only input is told it holds NO document..." $?
grep -q 'concatenated' <<< "$OUT_WS"
[ $? -ne 0 ]
check "...and is NOT told about concatenation, which cannot apply at count 0" $?
# SELF-PROOF: the two-document case must still get the concatenation sentence.
OUT_TWO19="$({ cat "$RETAINED_JSON"; echo '{}'; } | bash scripts/report.sh 2>&1)"
grep -q 'concatenated' <<< "$OUT_TWO19"
check "SELF-PROOF: a genuine 2-document stream DOES still get the concatenation sentence" $?

# ---------------------------------------------------------------------------
# ROUND-20 FINDING 2 -- `column` IS AN UNGUARDED EXTERNAL, AND THIS IS THE
# THIRD TIME THIS FILE HAS SHIPPED ONE.
# Round-5 F1 was `sed` (rc 127, the level list dropped). Round-6 F1 was
# `cat`. Round-19 F3 added a preflight for `jq` and gave a reason that
# applies to `column` WORD FOR WORD -- "this script's Usage block advertises
# standalone invocation, so output.sh's preflight does not cover the path an
# operator is told they may take" -- and the fix stopped at the instance.
# That is pattern (b): the stated reason, not a missing guard, bounded the
# coverage.
# Measured on the shipped bytes with a PATH holding only `jq` and `bash`:
#   rc=127
#   scripts/report.sh: line 558: column: command not found
#   ...and the ENTIRE `RETAINED RESOURCES` section is gone.
# A bash internal leaked and R-8's surface vanished: clause 3 and clause 2
# together, which is exactly what round-5 F1 recorded.
# WHY NO TEST COULD CATCH IT: CASE 14's stub PATH is built from
# `for _b in jq column`, so `column` was always present in the one case
# written to withhold dependencies.
# CASE 27 — a missing `column` is named, not leaked.
echo "CASE 27: a missing column is named in report.sh's own voice"
COL_DIR="$(o7_mktemp_d)"
for _b in bash jq cat head sed printf grep tr sort awk; do
  _r="$(command -v "$_b" 2>/dev/null)" && ln -sf "$_r" "$COL_DIR/$_b"
done
OUT_NOCOL="$(PATH="$COL_DIR" bash scripts/report.sh "$RETAINED_JSON" 2>&1)"; RC_NOCOL=$?
# SELF-PROOF: the stub PATH really lacks `column` but HAS `jq`, so this case
# cannot pass by re-testing CASE 26's jq preflight.
PATH="$COL_DIR" command -v column >/dev/null 2>&1
[ $? -ne 0 ]
check "SELF-PROOF: the stub PATH really lacks \`column\`" $?
PATH="$COL_DIR" command -v jq >/dev/null 2>&1
check "SELF-PROOF: ...and still HAS \`jq\`, so CASE 26's guard is not what fires" $?
[ "$RC_NOCOL" -ne 0 ]
check "a missing column exits non-zero" $?
[ "$RC_NOCOL" -ne 127 ]
check "a missing column does not exit 127 (that is the shell's verdict, not this script's)" $?
grep -q '^report: FAILED' <<< "$OUT_NOCOL"
check "a missing column gets report.sh's own voice, anchored (clause 3)" $?
grep -qi 'column' <<< "$OUT_NOCOL"
check "a missing column is NAMED in the message" $?
grep -qE 'command not found|line [0-9]+:' <<< "$OUT_NOCOL"
[ $? -ne 0 ]
check "a missing column leaks no bash internals (clause 3)" $?

# ---------------------------------------------------------------------------
# ROUND-21 FINDING 5 -- A MALFORMED *UNRELATED* ENTRY DESTROYS R-8's SURFACE
# AT rc 5, IN jq's VOICE.
# Measured on the shipped bytes:
#   $ printf '{"a":1,"retained_resources":{"value":["egress"],...}}' | report.sh
#   jq: error (at <stdin>:1): Cannot index number with string "sensitive"
#   NAME  VALUE  SENSITIVE                       <- bare header, no rows
#   ...and NO `RETAINED RESOURCES` SECTION AT ALL.            rc 5
# The CAUSE is pre-existing table behaviour (HEAD exits 5 the same way). The
# CONSEQUENCE is new and is O-07's: this item put a load-bearing R-8 section
# BELOW that crash, so an unrelated malformed entry now silences the surface
# R-8 exists to provide. It is also exactly the outcome this file's own
# non-object guard calls out -- "a dependency's crash, not this script's
# verdict, which clause 3 forbids".
# WHY A WELL-FORMED ENTRY WITH A SCALAR VALUE MUST STILL RENDER: the
# difference is the ENTRY, not the value. `terraform output -json` emits
# `{key: {value, type, sensitive}}`, and
# tests/data/retained_scalar_terraform_output.json is exactly that with a
# STRING value -- it renders a shape banner at rc 0 and must keep doing so.
# The guard therefore asks only what `terraform output -json` guarantees.
# CASE 28 — a malformed ENTRY is rejected before it can silence R-8.
echo "CASE 28: a malformed entry is rejected in report.sh's voice, not jq's"
OUT_BADENT="$(printf '%s' '{"a":1,"retained_resources":{"value":["egress"],"sensitive":false,"type":["list","string"]}}' | bash scripts/report.sh 2>&1)"; RC_BADENT=$?
[ "$RC_BADENT" -ne 0 ]
check "a malformed entry exits non-zero" $?
[ "$RC_BADENT" -ne 5 ]
check "a malformed entry does not exit 5 (that is jq's verdict, not this script's)" $?
grep -q '^report: FAILED' <<< "$OUT_BADENT"
check "a malformed entry gets report.sh's own voice, anchored (clause 3)" $?
grep -q 'jq: error' <<< "$OUT_BADENT"
[ $? -ne 0 ]
check "a malformed entry leaks no jq internals (clause 3)" $?
# THE MESSAGE MUST NAME THE OFFENDING KEY, NOT JUST COMPLAIN. An operator
# with forty outputs needs to know which one. (The first version of this
# assertion was a convoluted nest of greps that tested for the letter "a" in
# the output of another grep -- it failed on a CORRECT message, which is the
# same vacuity class round-21 F3 just closed in the header oracle, written
# the same hour.)
grep -qi 'malformed' <<< "$OUT_BADENT"
check "the message says an entry is malformed" $?
grep -qE 'malformed: .*\ba\b' <<< "$OUT_BADENT"
check "the message NAMES the offending key (\`a\`)" $?
# ...AND THE REGRESSIONS THIS COULD CAUSE. A well-formed entry whose VALUE is
# a scalar is a DIFFERENT case and must still render its banner at rc 0.
OUT_SCALAR28="$(bash scripts/report.sh tests/data/retained_scalar_terraform_output.json 2>&1)"; RC_SCALAR28=$?
[ "$RC_SCALAR28" -eq 0 ]
check "SELF-PROOF: a well-formed entry with a SCALAR value still exits 0" $?
grep -q 'Cannot list retained levels' <<< "$OUT_SCALAR28"
check "SELF-PROOF: ...and still gets its shape banner" $?
OUT_OK28="$(bash scripts/report.sh "$RETAINED_JSON" 2>&1)"
grep -qE '^ *bastion +deliberate' <<< "$(retained_section "$(after_json "$OUT_OK28")")"
check "SELF-PROOF: an ordinary document still renders the RETAINED section" $?

# ---------------------------------------------------------------------------
# ROUND-23 FINDING 1 -- CASE 29 IS INVERTED, BECAUSE THE REASON FOR NOT
# GUARDING WAS MEASURABLY FALSE.
# Round 22 recorded the twentieth shape (DUPLICATE TOP-LEVEL KEYS, which
# render a complete-looking FALSE report at rc 0) as a KNOWN GAP, on the
# stated ground that "`jq` cannot see a duplicate key ... the tools that CAN
# see it would add a THIRD external". **THE SECOND HALF IS FALSE AND THE
# FIRST IS TOO STRONG.** A jq-only detector exists and needs no new external:
#
#   close=$(jq -n --stream '[inputs|select(length==1 and (.[0]|length)==2)]|length')
#   keys=$(jq '[keys[]]|length')
#   close > keys  <=>  a duplicate top-level key
#
# jq's PARSER discards the earlier duplicate, but its STREAM still emits a
# close event for every key OCCURRENCE -- so counting close events against
# parsed keys sees exactly what the parsed document cannot.
# WHY IT IS EXACT HERE: the round-21 entry-shape guard already forces every
# top-level value to be an object WITH a `value` key, so there is exactly one
# close event per top-level key occurrence. The guard therefore has to run
# AFTER that one, and does.
# MEASURED CLEAN on `{}`, a single key, two distinct keys, an empty-object
# value, an empty-array value, a null value, and ALL TEN shipped
# `tests/data/retained_*.json` fixtures -- and DUP on the round-22 document.
# WHAT ROUND 22 GOT RIGHT, AND IT MATTERS: the `--stream` LEAF-COUNT
# comparison it tried really is unsound (it calls `{}` and the shipped
# fixtures duplicates), and the round-23 reviewer re-verified that. The
# defect was generalising ONE rejected formulation into a CAPABILITY claim --
# "jq cannot see it" -- and then letting that claim bound the fix. This row's
# own words: a wrong reason is not a harmless decoration, it is what bounds
# the next fix. That is pattern (b), in the artefact written to record a gap.
# CASE 29 — duplicate top-level keys are REJECTED (was a tripwire; inverted).
echo "CASE 29: duplicate top-level keys are rejected, not silently last-wins"
DUP_JSON='{"retained_resources":{"sensitive":false,"type":["list","string"],"value":["egress","aks"]},"retained_resources":{"sensitive":false,"type":["list","string"],"value":["bastion"]}}'
OUT_DUP="$(printf '%s' "$DUP_JSON" | bash scripts/report.sh 2>&1)"; RC_DUP=$?
# SELF-PROOF: jq's PARSER really does keep only the last duplicate -- which is
# why the parsed document cannot reveal this and the STREAM must.
[ "$(printf '%s' "$DUP_JSON" | jq -r '.retained_resources.value | join(",")')" = "bastion" ]
check "SELF-PROOF: jq's parser keeps only the LAST duplicate, so the parsed doc cannot see it" $?
# SELF-PROOF: ...and the STREAM does, which is what makes the guard possible.
[ "$(printf '%s' "$DUP_JSON" | jq -n --stream '[inputs|select(length==1 and (.[0]|length)==2)]|length')" -gt \
  "$(printf '%s' "$DUP_JSON" | jq '[keys[]]|length')" ]
check "SELF-PROOF: the STREAM emits more close events than there are parsed keys" $?
[ "$RC_DUP" -ne 0 ]
check "a duplicate-key document exits non-zero (clause 2)" $?
grep -q '^report: FAILED' <<< "$OUT_DUP"
check "a duplicate-key document gets report.sh's own voice, anchored (clause 3)" $?
grep -qi 'duplicate' <<< "$OUT_DUP"
check "the message says the document has a duplicate key" $?
grep -qE "$P_BASTION_ROW" <<< "$OUT_DUP"
[ $? -ne 0 ]
check "a duplicate-key document renders NO table (the false report is gone)" $?
# ROUND-24 FINDING 1 -- THE ROUND-23 GUARD MISSED A WHOLE SUB-CLASS, AND THE
# SENTENCE CALLING IT "EXACT" WAS FALSE.
# Round 23 counted only CLOSE events, and reasoned that the entry-shape guard
# "forces every top-level value to be an object WITH a `value` key, which is
# what makes the count exact". That cannot hold for duplicates: the
# entry-shape guard runs on the PARSED document, which contains only the
# SURVIVING occurrence -- the DISCARDED ones are unconstrained. A scalar,
# `null`, `{}` or `[]` earlier occurrence emits a LEAF event, not a close
# event, so it was invisible and all four rendered a complete-looking FALSE
# report at rc 0. Counting LEAF *or* CLOSE events at depth 1 counts
# OCCURRENCES, which is the thing the guard actually needs.
# THIS IS ROUND-23 F1's OWN DEFECT INSIDE THE FIX FOR ROUND-23 F1: one
# formulation was validated on the cases to hand and then described as exact.
# A FLAG, NOT `break` + `$?`. The first version of this loop ended with
# `|| { echo ...; break; }` and then tested `$?` -- which is the ECHO's
# status, so it reported PASS while printing "MISSED". An assertion whose
# subject is the last command of a loop body is not an assertion about the
# loop; measured here as a green check over a real miss.
_dup_missed=""
for _earlier in '"egress"' 'null' '{}' '[]'; do
  _d="{\"retained_resources\":${_earlier},\"retained_resources\":{\"sensitive\":false,\"type\":[\"list\",\"string\"],\"value\":[\"bastion\"]}}"
  printf '%s' "$_d" | bash scripts/report.sh >/dev/null 2>&1
  [ $? -ne 0 ] || _dup_missed="${_dup_missed} ${_earlier}"
done
[ -z "$_dup_missed" ]
check "duplicates whose EARLIER value is a scalar, null, {} or [] are caught too" $?
[ -n "$_dup_missed" ] && echo "    missed earlier values:${_dup_missed}"
# SELF-PROOF: those four really are invisible to a CLOSE-only count, so this
# arm is not re-testing the object-valued case already covered above.
_dscalar='{"retained_resources":"egress","retained_resources":{"sensitive":false,"type":["list","string"],"value":["bastion"]}}'
[ "$(printf '%s' "$_dscalar" | jq -n --stream '[inputs|select(length==1 and (.[0]|length)==2)]|length')" \
  -eq "$(printf '%s' "$_dscalar" | jq '[keys[]]|length')" ]
check "SELF-PROOF: a CLOSE-only count cannot see a scalar earlier duplicate" $?
# ...AND THE REGRESSIONS THIS COULD CAUSE, which are the whole risk of a
# counting guard: every legitimate shape must still render.
for _f in tests/data/retained_*.json; do
  bash scripts/report.sh "$_f" >/dev/null 2>&1
  [ $? -eq 0 ] || { echo "    regression on $_f"; break; }
done
check "SELF-PROOF: all ten shipped retained_*.json fixtures still exit 0" $?
RC_BRACE29=0; printf '{}' | bash scripts/report.sh >/dev/null 2>&1 || RC_BRACE29=$?
[ "$RC_BRACE29" -eq 0 ]
check "SELF-PROOF: \`{}\` still exits 0 under the duplicate-key guard" $?
for _v in '{"a":{"value":{}}}' '{"a":{"value":[]}}' '{"a":{"value":null}}'; do
  printf '%s' "$_v" | bash scripts/report.sh >/dev/null 2>&1
  [ $? -eq 0 ] || { echo "    regression on $_v"; break; }
done
check "SELF-PROOF: empty-object, empty-array and null VALUES still exit 0" $?

# ---------------------------------------------------------------------------
# ROUND-23 FINDING 2 -- THE REJECTION PATHS MUST BE HERMETIC TOO.
# CASE 14 proves the SUCCESS path needs nothing beyond the preflighted
# `jq`+`column`. Nothing proved the same of the REJECTION paths, and those
# are where this script does its most distinctive work: EIGHTEEN guards
# reached by TWENTY paths (two guards answer two shapes each), each
# printing its own sentence. A guard that reaches for an unpreflighted
# command while refusing something fails at rc 127 with a bash internal
# instead of its message -- which is rounds 5, 6 and 20 exactly (`sed`,
# `cat`, `column`, each an rc-127 that silenced R-8).
# THIS IS THE AUTHORITATIVE CHECK THE DERIVATION COMMENT IN scripts/report.sh
# NOW DEFERS TO: a grep cannot enumerate shell command positions -- three
# consecutive rounds widened one and three consecutive rounds found a
# position it missed -- but EXECUTION under a hermetic PATH cannot be fooled
# about what a path actually invokes.
# CASE 30 — all EIGHTEEN guards that can REFUSE, over TWENTY paths.
echo "CASE 30: the REJECTION paths need nothing beyond the preflighted externals"
H30="$(o7_mktemp_d)"
for _b in jq column; do ln -sf "$(command -v "$_b")" "$H30/$_b"; done
h30_run() {   # $1 = label, then the args/stdin shape
  local _lbl="$1"; shift
  local _out _rc
  _out="$(env -i PATH="$H30" HOME="$H30" /bin/bash "$@" 2>&1)"; _rc=$?
  [ "$_rc" -ne 127 ]
  check "rejection path [$_lbl] does not exit 127 under a hermetic PATH (got $_rc)" $?
  grep -qE 'command not found' <<< "$_out"
  [ $? -ne 0 ]
  check "rejection path [$_lbl] leaks no 'command not found'" $?
  grep -q '^report: FAILED' <<< "$_out"
  check "rejection path [$_lbl] still speaks in report.sh's own voice" $?
}
H30_DIR="$(o7_mktemp_d)"
H30_VOID="$(o7_mktemp_d)"   # a PATH holding NOTHING: used by h30_void_run below
h30_run "a directory argument"  scripts/report.sh "$H30_DIR"
h30_run "a missing argument"    scripts/report.sh "$H30_DIR/nope.json"
h30_run "an empty-string arg"   scripts/report.sh ""
h30_run "extra arguments"       scripts/report.sh "$RETAINED_JSON" /etc/hostname
# The CONTENT rejections, which run furthest into the script -- these are the
# ones most likely to reach for something unpreflighted.
H30_EMPTY="$H30_DIR/empty.json"; : > "$H30_EMPTY"
h30_run "an empty document"     scripts/report.sh "$H30_EMPTY"
printf '%s' '[]'                       > "$H30_DIR/arr.json";   h30_run "a JSON array"        scripts/report.sh "$H30_DIR/arr.json"
printf '%s' '{"a":{"value":"b"}'       > "$H30_DIR/trunc.json"; h30_run "a truncated document" scripts/report.sh "$H30_DIR/trunc.json"
printf '%s' '{"a":1}'                  > "$H30_DIR/bad.json";   h30_run "a malformed entry"    scripts/report.sh "$H30_DIR/bad.json"
{ cat "$RETAINED_JSON"; echo '{}'; }   > "$H30_DIR/two.json";   h30_run "two documents"        scripts/report.sh "$H30_DIR/two.json"
printf '%s' "$DUP_JSON"                > "$H30_DIR/dup.json";   h30_run "a duplicate key"      scripts/report.sh "$H30_DIR/dup.json"
# ROUND-24 FINDING 2 -- THE PRE-PREFLIGHT GUARDS ARE THE RISKY HALF, AND
# THEY WERE THE ONES THIS CASE DID NOT REACH.
# CASE 30 covered ten paths while the derivation above counts EIGHTEEN
# guards, and the sentence in scripts/report.sh that downgrades the grep to
# advisory said "every REJECTION path". The omitted ones are not a random
# remainder: they are the guards that run BEFORE the `jq`/`column` preflight,
# i.e. exactly where an unguarded external could not be caught by the
# preflight at all. The over-promise was on the risky half.
H30_SUB="$(o7_mktemp_d)"
h30_fd() {   # $1 = label, $2 = the redirection to apply to fd 0
  local _lbl="$1" _redir="$2" _out _rc
  _out="$(env -i PATH="$H30" HOME="$H30" /bin/bash -c \
          "eval \"exec 0$_redir\"; exec /bin/bash scripts/report.sh" 2>&1)"; _rc=$?
  [ "$_rc" -ne 127 ]
  check "pre-preflight path [$_lbl] does not exit 127 under a hermetic PATH (got $_rc)" $?
  grep -qE 'command not found' <<< "$_out"
  [ $? -ne 0 ]
  check "pre-preflight path [$_lbl] leaks no 'command not found'" $?
  grep -q '^report: FAILED' <<< "$_out"
  check "pre-preflight path [$_lbl] still speaks in report.sh's own voice" $?
}
h30_fd "stdin is a DIRECTORY"   "< $H30_SUB"
h30_fd "stdin is CLOSED"        "<&-"
h30_fd "stdin is WRITE-ONLY"    "> /dev/null"
# The argument-side pre-preflight guards.
h30_run "an unreadable file"    scripts/report.sh /proc/self/mem
printf ' ' > "$H30_SUB/blank.json"
h30_run "a blank document"      scripts/report.sh "$H30_SUB/blank.json"
# ROUND-27 FINDING 4 -- THE BANNER SAID "EVERY", AND THREE GUARDS WERE NOT
# IN IT. Fifteen PATHS ran here, reaching only THIRTEEN guards -- ROUND-29
# FINDING 3 found this still saying "fifteen of the EIGHTEEN guards", the
# SAME path-vs-guard confusion round-28 F1 had just fixed, left standing
# 45 lines above its own fix, so one file stated both "fifteen guards"
# and "eighteen paths reached SIXTEEN guards" about one tree.
# The three missing were the
# raw-NUL guard, the escaped-NUL guard and the unopenable-argument guard --
# and the first of those runs BEFORE the preflight, i.e. in the half
# round-24 F2 had already named as the risky one. The fix round 24 applied
# was scoped to the five paths ITS finding named rather than to the class
# "every guard that can refuse", which is pattern (2) for the second time in
# this one case. The banner is now DERIVED from the guard count rather than
# asserted, and the three paths are here.
H30_NUL="$H30_DIR/nul.json"
printf '{"retained_resources":{"sensitive":false,"type":["list","string"],"value":["ba\0stion"]}}' > "$H30_NUL"
h30_run "a RAW NUL document"    scripts/report.sh "$H30_NUL"
printf '%s' '{"retained_resources":{"sensitive":false,"type":["list","string"],"value":["ba\u0000stion"]}}' > "$H30_DIR/escnul.json"
h30_run "an ESCAPED NUL document" scripts/report.sh "$H30_DIR/escnul.json"
# The unopenable argument needs a LISTENING socket, so it reuses CASE 21's
# fixture with the subject confined to the hermetic PATH (see that file).
# ROUND-28 FINDING 5: this said "CASE 12's fixture". The fixture is used at
# the CASE 21 banner's run; CASE 12 is "UNKNOWN MUST NOT GUESS WHY" and
# touches no socket. `check_refs.py` cannot catch it -- CASE 12 EXISTS, so
# the citation resolves; it is simply the wrong case. A citation checker
# proves a target exists, never that it is the RIGHT target.
H30_SOCK="$(timeout 30 env O7_HERMETIC_PATH="$H30" python3 -I tests/data/listening_socket_arg.py scripts/report.sh 2>&1)"
grep -q 'RC=1' <<< "$H30_SOCK"
check "rejection path [an unopenable argument] exits 1 under a hermetic PATH" $?
grep -qE 'command not found' <<< "$H30_SOCK"
[ $? -ne 0 ]
check "rejection path [an unopenable argument] leaks no 'command not found'" $?
grep -q 'could not be opened' <<< "$H30_SOCK"
check "rejection path [an unopenable argument] still speaks in report.sh's own voice" $?
# SELF-PROOF, AND IT MEASURED SOMETHING BETTER THAN IT ASKED FOR: this was
# first written to expect the PREFLIGHT's message under a PATH holding
# nothing, on the assumption that an empty PATH must be felt somewhere. It
# FAILED, and the reason is the point -- the unopenable-argument guard runs
# BEFORE the `jq`/`column` preflight, so it never reaches it. The honest
# assertion is therefore stronger than the one intended: this guard refuses
# in report.sh's own voice with NO external available at all.
_void_out="$(timeout 30 env O7_HERMETIC_PATH="$H30_VOID" python3 -I tests/data/listening_socket_arg.py scripts/report.sh 2>&1)"
grep -q 'could not be opened' <<< "$_void_out"
check "SELF-PROOF: the unopenable guard refuses with an EMPTY PATH (pre-preflight)" $?
grep -qE 'command not found|No such file' <<< "$_void_out"
[ $? -ne 0 ]
check "SELF-PROOF: ...leaking nothing, so it reaches for no external at all" $?
grep -q 'RC=1' <<< "$_void_out"
check "SELF-PROOF: ...at rc 1, the same verdict the preflighted run gives" $?
# ROUND-28 FINDING 1 -- THE TWO GUARDS THIS CASE STILL DID NOT REACH, AND
# THE COUNTING ERROR THAT HID THEM. Round 27 added three paths, called the
# total EIGHTEEN and declared "every guard that can REFUSE is exercised
# hermetically". EIGHTEEN was the count of PATHS, not of GUARDS.
# GUARDS ARE NAMED BY PREDICATE HERE, NOT BY LINE (ROUND-30 FINDING 2):
# round 29 made exactly that fix in scripts/report.sh after four `file:line`
# citations drifted -- one onto a DIFFERENT REAL GUARD -- and did not GREP,
# so the same four numbers stood on in THIS file, in the present tense, and
# all four had themselves become comment lines. R-30's grep rule missed by
# the round that invoked it, for the third consecutive round, which is why
# `tests/check_refs.py` now RESOLVES `file:line` citations instead.
# `stdin CLOSED` and `stdin WRITE-ONLY` are one guard
# (`if ! IFS= read -r -N 0 _probe`), and `a blank document` and `two
# documents` are one guard (`if [ "$_doc_count" -ne 1 ]`). Eighteen paths
# therefore reached only SIXTEEN guards, and the two left out were the
# post-slurp failing-stream probe (`if [ -z "$INPUT" ]` in `slurp_stdin`)
# and -- worst of all -- THE EXTERNAL PREFLIGHT ITSELF
# (`if ! command -v "$_bin"`). Proven to matter, not argued: piping
# both messages through an unpreflighted `sed` left the suite at a FULL
# GREEN, 347 passed / 0 failed. That is the rc-127-instead-of-a-message
# defect of rounds 5, 6 and 20, surviving inside the case written to
# prevent it, because a count of paths was read as a count of guards --
# the very distinction scripts/report.sh's "GUARDS AND SHAPES ARE NOT 1:1"
# paragraph states and this case ignored.
# `tests/mutate_o07.py` now carries both mutations, so the two paths below
# are falsifiable rather than merely present.
# THE PREFLIGHT, which needs a VALID document so that no earlier guard
# answers first, and a PATH where neither external exists.
# RESULT GOES IN A GLOBAL, NOT THROUGH `$(...)`: the first draft of this
# helper ended with `printf '%s' "$_out"` and was CALLED in a command
# substitution, which runs it in a SUBSHELL -- so its three `check` calls
# incremented a counter that died with the subshell and the suite scored
# 351 instead of 354. A test harness that loses assertions silently is the
# same class as a guard that fails silently, and it was caught only by the
# total not matching the arithmetic.
H30_VOID_OUT=""
h30_void_run() {   # $1 = label, then the args; PATH holds NOTHING
  local _lbl="$1"; shift
  local _out _rc
  _out="$(env -i PATH="$H30_VOID" HOME="$H30_VOID" /bin/bash "$@" 2>&1)"; _rc=$?
  H30_VOID_OUT="$_out"
  [ "$_rc" -ne 127 ]
  check "rejection path [$_lbl] does not exit 127 with an EMPTY PATH (got $_rc)" $?
  grep -qE 'command not found' <<< "$_out"
  [ $? -ne 0 ]
  check "rejection path [$_lbl] leaks no 'command not found'" $?
  grep -q '^report: FAILED' <<< "$_out"
  check "rejection path [$_lbl] still speaks in report.sh's own voice" $?
}
h30_void_run "the external preflight" scripts/report.sh "$RETAINED_JSON"
grep -q 'is not on PATH' <<< "$H30_VOID_OUT"
check "...and it is the PREFLIGHT that answered, not an earlier guard" $?
# THE POST-SLURP FAILING-STREAM PROBE, via CASE 21's stdin fixture under the
# same confinement the argument twin uses.
H30_STREAM="$(timeout 30 env O7_HERMETIC_PATH="$H30" python3 -I tests/data/listening_socket_stdin.py scripts/report.sh 2>&1)"
grep -q 'RC=1' <<< "$H30_STREAM"
check "rejection path [a failing stdin STREAM] exits 1 under a hermetic PATH" $?
grep -qE 'command not found' <<< "$H30_STREAM"
[ $? -ne 0 ]
check "rejection path [a failing stdin STREAM] leaks no 'command not found'" $?
grep -q 'the input stream could not be read' <<< "$H30_STREAM"
check "rejection path [a failing stdin STREAM] speaks in report.sh's own voice" $?
# ...and the count this case now covers is DERIVED from the script, not typed.
[ "$(grep -cE '^ *(reject_directory |reject_unreadable_regular_file |if \[ ! -r "\$1" \]|if \[ -z "\$1" \]|if \[ \$# -gt 1 \]|if ! IFS= read -r -N 0|if ! \{ exec 9<|if \[ -z "\$INPUT" \]|if ! command -v "\$_bin"|if \[ "\$\{HAD_NUL:-0\}" -ne 0 \]|if \[ -z "\$_doc_count" \]|if \[ "\$_doc_count" -ne 1 \]|if \[ -n "\$_ev_raw" \]|if echo "\$INPUT" \| jq -e|if ! echo "\$INPUT" \| jq -e)' scripts/report.sh)" -eq 18 ]
check "SELF-PROOF: scripts/report.sh still derives EIGHTEEN guards (banner's basis)" $?
# SELF-PROOF: these really are PRE-preflight -- the preflight's own message
# must NOT be what any of them printed, or the case proves nothing about the
# guards that run before it.
_pre_out="$(env -i PATH="$H30" HOME="$H30" /bin/bash -c \
            "exec 0<&-; exec /bin/bash scripts/report.sh" 2>&1)"
grep -q 'is not on PATH' <<< "$_pre_out"
[ $? -ne 0 ]
check "SELF-PROOF: a pre-preflight guard answers BEFORE the external preflight does" $?
# SELF-PROOF: the hermetic PATH really is hermetic -- `cat` and `sed` must be
# ABSENT, or every assertion above passes for the wrong reason.
env -i PATH="$H30" /bin/bash -c 'command -v cat' >/dev/null 2>&1
[ $? -ne 0 ]
check "SELF-PROOF: \`cat\` is absent from the hermetic PATH" $?
env -i PATH="$H30" /bin/bash -c 'command -v sed' >/dev/null 2>&1
[ $? -ne 0 ]
check "SELF-PROOF: \`sed\` is absent from the hermetic PATH" $?

# ---------------------------------------------------------------------------
# ROUND-24 FINDING 3 -- THE TWENTY-FIRST SHAPE IS GUARDED NOW, AND THE ENTRY
# THAT SAID IT COULD NOT BE WAS WRONG IN BOTH OF ITS MEASURED CLAIMS.
# Round 23 recorded a NUL-bearing document as known-unguarded because
# "`read` truncates there" and detection would need "a new external".
# BOTH MEASURED FALSE: `read -r` DROPS the NUL and KEEPS the remainder
# (`printf 'a\0b\n' | { IFS= read -r x; }` yields `ab`, which is why the
# shape alters a level name rather than truncating it), and
# `IFS= read -r -d ''` is a PURE-BASH detector that needs no external and
# works on STDIN with no rewind, because each successful read IS a NUL.
# THAT IS THE SECOND CAPABILITY CLAIM THIS ITEM INVENTED AND A REVIEWER
# DISPROVED IN CONSECUTIVE ROUNDS -- duplicate keys was the first (round-23
# F1), this is the second. The pattern is not "the guard was missing"; it is
# "a sentence asserting the guard was impossible went unchecked".
# CASE 31 — a NUL-bearing document is rejected (was the known gap; inverted).
echo "CASE 31: a NUL-bearing document is rejected, not rendered with an altered name"
NUL_DIR="$(o7_mktemp_d)"
printf '{"retained_resources":{"sensitive":false,"type":["list","string"],"value":["ba\0stion","egress"]},"retained_resources_explicit":{"sensitive":false,"type":["list","string"],"value":[]}}' > "$NUL_DIR/nul.json"
# SELF-PROOF: the real bytes are INVALID JSON, so rendering them at rc 0 was
# never defensible -- jq itself refuses the file.
jq -e . < "$NUL_DIR/nul.json" >/dev/null 2>&1
[ $? -ne 0 ]
check "SELF-PROOF: the NUL fixture's real bytes are invalid JSON (jq refuses it)" $?
# SELF-PROOF: `read` ALTERS rather than truncates -- the round-23 entry said
# the opposite, and the distinction is the whole harm.
[ "$(printf 'a\0b\n' | { IFS= read -r _x; printf '%s' "$_x"; })" = "ab" ]
check "SELF-PROOF: \`read -r\` DROPS the NUL and keeps the rest (alters, not truncates)" $?
OUT_NUL_ARG="$(bash scripts/report.sh "$NUL_DIR/nul.json" 2>&1)"; RC_NUL_ARG=$?
[ "$RC_NUL_ARG" -ne 0 ]
check "a NUL-bearing ARGUMENT exits non-zero" $?
grep -q '^report: FAILED' <<< "$OUT_NUL_ARG"
check "a NUL-bearing ARGUMENT gets report.sh's own voice, anchored" $?
grep -qE "$P_BASTION_ROW" <<< "$OUT_NUL_ARG"
[ $? -ne 0 ]
check "a NUL-bearing ARGUMENT renders NO altered level name" $?
# THE STDIN BRANCH, which has no rewind and is the one scripts/output.sh uses.
OUT_NUL_IN="$(bash scripts/report.sh < "$NUL_DIR/nul.json" 2>&1)"; RC_NUL_IN=$?
[ "$RC_NUL_IN" -ne 0 ]
check "a NUL-bearing STDIN stream exits non-zero (no rewind needed)" $?
grep -q '^report: FAILED' <<< "$OUT_NUL_IN"
check "a NUL-bearing STDIN stream gets report.sh's own voice, anchored" $?
# ...AND THE REGRESSION: every clean document must still render.
_nul_regress=""
for _f in tests/data/retained_*.json; do
  bash scripts/report.sh "$_f" >/dev/null 2>&1 || _nul_regress="${_nul_regress} $_f"
done
[ -z "$_nul_regress" ]
check "SELF-PROOF: every shipped retained_*.json still exits 0 under the NUL guard" $?
# ROUND-25 FINDING 5: the loop above is VACUOUS on an empty glob, and the
# word "ten" in its label went stale the moment an eleventh fixture could
# land. The count is derived at run time now, and the label no longer
# carries a number -- every comparable claim in this suite has a self-proof
# and this one did not.
[ "$(ls tests/data/retained_*.json 2>/dev/null | wc -l)" -ge 10 ]
check "SELF-PROOF: the fixture glob is non-empty (>= 10 files), so that loop is not vacuous" $?
[ -n "$_nul_regress" ] && echo "    regressed:${_nul_regress}"

# ---------------------------------------------------------------------------
# ROUND-25 FINDINGS 1 AND 2 -- BOTH ROUND-23/24 GUARDS WERE SCOPED TO THE
# INSTANCE THEIR FINDING NAMED, AND BOTH LEFT THE CLASS OPEN.
# F1: the duplicate-key guard compared counts at DEPTH 1 only, so a duplicate
#     INSIDE an entry -- `{"retained_resources":{...,"value":["egress","aks"],
#     "value":["bastion"]}}` -- rendered a complete table showing ONLY
#     `bastion` at rc 0. The header even said "DUPLICATE TOP-LEVEL KEY",
#     which is the sentence that bounded it.
# F2: the NUL guard detected only the RAW byte. The JSON-ESCAPED `\u0000` is
#     VALID JSON, so it never reaches `HAD_NUL`, and it is strictly MORE
#     reachable than the raw form -- it survives every editor and tool. It
#     rendered `bastion` at rc 0 AND leaked a bash internal to stderr
#     ("warning: command substitution: ignored null byte in input"), which is
#     clause 3, the thing the guard's own message promises to prevent.
# THE GENERAL FORM REPLACES THE DEPTH-1 COUNT: comparing stream events of the
# RAW text against the RE-SERIALISED document counts duplicates at ANY depth,
# because jq drops the earlier occurrence when it re-serialises. Measured:
# nested 11 vs 8, top-level 5 vs 3, and EQUAL on `{}`, a single key, two
# distinct keys, a deeply nested value and all ten shipped fixtures.
# CASE 32 — duplicates at ANY depth, and the escaped NUL.
echo "CASE 32: a duplicate at ANY depth, and an ESCAPED NUL, are both rejected"
NEST_DUP='{"retained_resources":{"sensitive":false,"type":["list","string"],"value":["egress","aks"],"value":["bastion"]},"retained_resources_explicit":{"sensitive":false,"type":["list","string"],"value":[]}}'
OUT_NEST="$(printf '%s' "$NEST_DUP" | bash scripts/report.sh 2>&1)"; RC_NEST=$?
# SELF-PROOF: the depth-1 counter CANNOT see this, so the case is not
# re-testing the guard CASE 29 already covers.
[ "$(printf '%s' "$NEST_DUP" | jq -n --stream '[inputs | select((length == 2 and (.[0] | length) == 1) or (length == 1 and (.[0] | length) == 2))] | length')" \
  -eq "$(printf '%s' "$NEST_DUP" | jq '[keys[]] | length')" ]
check "SELF-PROOF: a DEPTH-1 occurrence count cannot see a nested duplicate" $?
[ "$RC_NEST" -ne 0 ]
check "a duplicate key INSIDE an entry exits non-zero" $?
grep -q '^report: FAILED' <<< "$OUT_NEST"
check "a nested duplicate gets report.sh's own voice, anchored" $?
grep -qE "$P_BASTION_ROW" <<< "$OUT_NEST"
[ $? -ne 0 ]
check "a nested duplicate renders NO table (the false list is gone)" $?
# ---- the ESCAPED NUL ----
ESC_DIR="$(o7_mktemp_d)"
printf '%s' '{"retained_resources":{"sensitive":false,"type":["list","string"],"value":["ba\u0000stion","egress"]},"retained_resources_explicit":{"sensitive":false,"type":["list","string"],"value":[]}}' > "$ESC_DIR/esc.json"
# SELF-PROOF: it is VALID JSON and carries NO raw NUL, so the round-24 guard
# cannot be what rejects it.
jq -e . < "$ESC_DIR/esc.json" >/dev/null 2>&1
check "SELF-PROOF: the escaped-NUL fixture is VALID JSON (so HAD_NUL never fires)" $?
# A BYTE-COUNT COMPARISON, because a NUL cannot be passed to grep as an
# argument at all -- bash truncates the argument there, so `grep $'\x00'`
# silently searches for the EMPTY string and matches every file. That is the
# vacuous-assertion shape this suite keeps finding; `tr -d` measures it.
[ "$(tr -d '\0' < "$ESC_DIR/esc.json" | wc -c)" -eq "$(wc -c < "$ESC_DIR/esc.json")" ]
check "SELF-PROOF: ...and contains no RAW NUL byte" $?
OUT_ESC="$(bash scripts/report.sh "$ESC_DIR/esc.json" 2>&1)"; RC_ESC=$?
[ "$RC_ESC" -ne 0 ]
check "an ESCAPED-NUL document exits non-zero" $?
grep -q '^report: FAILED' <<< "$OUT_ESC"
check "an ESCAPED-NUL document gets report.sh's own voice, anchored" $?
grep -qE "$P_BASTION_ROW" <<< "$OUT_ESC"
[ $? -ne 0 ]
check "an ESCAPED-NUL document renders NO altered level name" $?
grep -qE 'warning: command substitution|ignored null byte' <<< "$OUT_ESC"
[ $? -ne 0 ]
check "an ESCAPED-NUL document leaks no bash internals (clause 3)" $?
# ROUND-26 FINDING 1 -- THE ROUND-25 GUARD MATCHED THE SERIALISED ESCAPE,
# NOT THE NUL CODEPOINT, AND FALSELY REJECTED A LEGITIMATE DOCUMENT.
# `jq -e 'tojson | test("\\\\u0000")'` matches a backslash followed by
# `u0000` in `tojson`'s OUTPUT -- so a string whose CONTENT is the literal
# text `\u0000` re-serialises to `\\u0000` and matches. Measured on a
# document with NO raw NUL and NO NUL codepoint: rc 1, ZERO bytes of stdout,
# and the message "the document contains an escaped NUL ... Re-run
# `terraform output -json` rather than editing its output" -- plausible,
# specific and false, which is round-19 F3's class. `scripts/output.sh` turns
# it into a whole-`task output` failure, not just the loss of R-8's section.
# WHY NOTHING CAUGHT IT: CASE 32's regression self-proofs are the shipped
# fixtures, `{}`, a flat entry and a nested value -- **not one of them
# contains a backslash**, so the guard whose entire risk is escape-sequence
# false positives got none of the false-positive pinning CASE 29 gives the
# duplicate guard. A regression arm is only as good as the shapes in it.
# The fix tests the CODEPOINT after decoding, in values AND keys.
ESC_LIT="$(o7_mktemp_d)"
printf '%s' '{"note":{"sensitive":false,"type":"string","value":"regex is \\u0000 literal"},"retained_resources":{"sensitive":false,"type":["list","string"],"value":["egress"]},"retained_resources_explicit":{"sensitive":false,"type":["list","string"],"value":[]}}' > "$ESC_LIT/lit.json"
# SELF-PROOF: the fixture really does carry a literal backslash and no NUL,
# so a pass here cannot come from the document being ordinary.
grep -q 'u0000' "$ESC_LIT/lit.json"
check "SELF-PROOF: the literal fixture really contains the text \\u0000" $?
[ "$(tr -d '\0' < "$ESC_LIT/lit.json" | wc -c)" -eq "$(wc -c < "$ESC_LIT/lit.json")" ]
check "SELF-PROOF: ...and contains no RAW NUL byte" $?
[ "$(jq -r '.note.value' < "$ESC_LIT/lit.json")" = 'regex is \u0000 literal' ]
check "SELF-PROOF: ...and its DECODED value is the literal text, not a NUL" $?
OUT_LIT="$(bash scripts/report.sh "$ESC_LIT/lit.json" 2>&1)"; RC_LIT=$?
[ "$RC_LIT" -eq 0 ]
check "a LITERAL \\u0000 in a value is ACCEPTED, not rejected (got rc $RC_LIT)" $?
grep -qE '^ *egress ' <<< "$(retained_section "$(after_json "$OUT_LIT")")"
check "...and the RETAINED section still renders its levels" $?
# The same literal in a KEY, which the serialised-escape form also tripped on.
printf '%s' '{"lit\\u0000eral":{"sensitive":false,"type":"string","value":"x"},"retained_resources":{"sensitive":false,"type":["list","string"],"value":["egress"]},"retained_resources_explicit":{"sensitive":false,"type":["list","string"],"value":[]}}' > "$ESC_LIT/key.json"
bash scripts/report.sh "$ESC_LIT/key.json" >/dev/null 2>&1
check "a LITERAL \\u0000 in a KEY is ACCEPTED too" $?
# ...and a REAL NUL in a KEY must still be caught -- the round-25 guard only
# ever looked at the whole serialisation, so key coverage was incidental.
printf '%s' '{"ba\u0000d":{"sensitive":false,"type":"string","value":"x"}}' > "$ESC_LIT/nulkey.json"
bash scripts/report.sh "$ESC_LIT/nulkey.json" >/dev/null 2>&1
[ $? -ne 0 ]
check "a REAL escaped NUL in a KEY is still rejected" $?
# ---- the regressions both guards could cause ----
_r25=""
for _f in tests/data/retained_*.json; do
  bash scripts/report.sh "$_f" >/dev/null 2>&1 || _r25="${_r25} $_f"
done
[ -z "$_r25" ]
check "SELF-PROOF: all shipped fixtures still exit 0 under both widened guards" $?
[ -n "$_r25" ] && echo "    regressed:${_r25}"
# A DERIVED count, not the word "ten" (round-25 F5): an empty glob would make
# the loop above vacuous, and "ten" goes stale the moment an eleventh lands.
[ "$(ls tests/data/retained_*.json 2>/dev/null | wc -l)" -ge 10 ]
check "SELF-PROOF: the fixture glob is non-empty and still has at least ten files" $?
for _d in '{}' '{"a":{"sensitive":false,"type":"string","value":"x"}}' '{"a":{"value":{"n":{"deep":[1,2,3]}}}}'; do
  printf '%s' "$_d" | bash scripts/report.sh >/dev/null 2>&1 || { _r25="x"; break; }
done
[ "$_r25" != "x" ]
check "SELF-PROOF: {}, a flat entry and a deeply nested value all still exit 0" $?

# ---------------------------------------------------------------------------
# ROUND-27 FINDING 5 -- THE DERIVED C0 SWEEP IN scripts/report.sh WAS WRONG,
# AND IT IS THE SECOND TIME THAT BLOCK HAS SHIPPED A FALSE MEASUREMENT.
# The entry dropped its COUNT at round 26 because the count had been wrong
# three times; what replaced it was a seven-row sweep introduced with the
# words "DERIVED INSTEAD, by sweeping C0 controls ... and reading what the
# table prints". Round 27 found the TAB row false. Re-running the whole
# sweep rather than the row the finding named -- pattern (2), which is the
# mistake this item keeps repeating -- found the NEWLINE row false too:
# (A THIRD ROW WAS ALSO FALSE AND ROUND 28 FOUND IT: U+0008 was recorded as
# "a terminal DISPLAYS `tion`". BACKSPACE ERASES ONE CHARACTER -- `bas\btion`
# shows `bation`. That clause entered at round 26 and was REPEATED by round
# 27's correction, in three files, which is why the entry now cites the
# command that measured it.)
#   TAB      claimed "`bas`, the rest is lost";      REALLY mis-columns --
#            `tion` renders in the RETAIN WAS column and shifts the retain
#            reason one column right. Round-15 F8 had this RIGHT
#            ("mis-columned, not split") and the round-26 rewrite replaced a
#            correct description with an underived one.
#   NEWLINE  claimed "`bas`, splits the row";        REALLY FABRICATES --
#            one element becomes TWO table rows, `bas` and `tion`, each
#            labelled `deliberate`, so the report invents a retained level
#            that the data does not contain.
# The fabrication is the worse of the two and nothing had ever named it: the
# section's whole job is to tell an operator which levels are retained, and
# a newline makes it name one that is not. It outranks a CRAFTED ESC
# sequence erasing a row, which only hides a row that IS real.
# ROUND-29 FINDING 4: this read "the ESC/BACKSPACE erasure the entry
# calls 'the worst'" and was wrong twice -- BACKSPACE cannot erase a row
# (round-28 F2's own finding), and the entry calls NEWLINE the worst,
# not ESC. A correction that invokes R-30's grep rule and was not itself
# grepped. A THIRD copy stood in tracker-status.md, which round 29 did
# not name and the grep found.
# WHY A COMMENT NEEDED A TEST: a prose sweep is a measurement that nothing
# re-runs. Both false rows reproduce in one command, so they are pinned here
# and the comment now has a checker behind it. Written in the COMMENT'S
# voice first and shown RED (`tion` present; two rows, not one), then
# inverted to what the bytes do.
# CASE 33 — the C0 residue the derivation records is what the table prints.
echo "CASE 33: the C0 sweep recorded in scripts/report.sh matches the bytes"
C0_DIR="$(o7_mktemp_d)"
# $1 is a JSON ESCAPE as it appears IN THE DOCUMENT (`\t`, `\u001b`), not a
# raw byte. Two drafts of this case got that wrong and the second is the
# instructive one: `$(printf '\t')` strips the byte, so the first fixtured
# plain documents; the second embedded the RAW byte and every document was
# REJECTED at rc 1 as invalid JSON -- because a raw control character inside
# a JSON string is a parse error, which is precisely why the sweep in
# scripts/report.sh measures the ESCAPED form. The control reaches the level
# name by DECODING, not by being written literally.
c33_doc() {   # $1 = the JSON escape to embed in a retained level name
  printf '%s' '{"retained_resources":{"sensitive":false,"type":["list","string"],"value":["bas'"$1"'tion","egress"]},"retained_resources_explicit":{"sensitive":false,"type":["list","string"],"value":["bas'"$1"'tion"]}}'
}
c33_rows() { retained_section "$(after_json "$1")" | grep -aE '^  [^ ]'; }
# ---- TAB: mis-columns, does NOT lose the remainder ----
c33_doc '\t' > "$C0_DIR/tab.json"
OUT_TAB="$(bash scripts/report.sh "$C0_DIR/tab.json" 2>&1)"; RC_TAB=$?
[ "$RC_TAB" -eq 0 ]
check "a TAB in a level name still exits 0 (it is NOT guarded, by design)" $?
TAB_ROW="$(c33_rows "$OUT_TAB" | grep -a '^  bas')"
grep -q 'tion' <<< "$TAB_ROW"
check "a TAB MIS-COLUMNS: the remainder of the name is NOT lost" $?
grep -qE '^  bas[[:space:]]+tion[[:space:]]+deliberate' <<< "$TAB_ROW"
check "...it lands in the RETAIN WAS column, shifting the reason one right" $?
# ---- NEWLINE: fabricates a second row, does not merely split ----
c33_doc '\n' > "$C0_DIR/nl.json"
OUT_NL="$(bash scripts/report.sh "$C0_DIR/nl.json" 2>&1)"; RC_NL=$?
[ "$RC_NL" -eq 0 ]
check "a NEWLINE in a level name still exits 0 (also unguarded, by design)" $?
[ "$(c33_rows "$OUT_NL" | grep -acE '^  (bas|tion) ')" -eq 2 ]
check "a NEWLINE FABRICATES: one element renders as TWO retained rows" $?
grep -qE '^  tion[[:space:]]+deliberate' <<< "$(c33_rows "$OUT_NL")"
check "...and the invented row carries a RETAIN WAS label of its own" $?
# ---- the four that DO merely corrupt the name in place ----
_c33_bad=""
for _pair in '08:\u0008' '0D:\r' '1B:\u001b' '7F:\u007f'; do
  _nm="${_pair%%:*}"
  c33_doc "${_pair#*:}" > "$C0_DIR/$_nm.json"
  _o="$(bash scripts/report.sh "$C0_DIR/$_nm.json" 2>&1)"
  [ $? -eq 0 ] && [ "$(c33_rows "$_o" | grep -acE '^  bas')" -eq 1 ] || _c33_bad="${_c33_bad} U+00$_nm"
done
[ -z "$_c33_bad" ]
check "U+0008/000D/001B/007F each corrupt the name IN PLACE: rc 0, one row" $?
[ -n "$_c33_bad" ] && echo "    sweep disagreed for:${_c33_bad}"
# ---- and the one that IS guarded, so the sweep's first row stays honest ----
c33_doc '\u0000' > "$C0_DIR/nul.json"
bash scripts/report.sh "$C0_DIR/nul.json" >/dev/null 2>&1
[ $? -ne 0 ]
check "U+0000 is the ONLY control the sweep records as REJECTED" $?
# SELF-PROOF: the TAB and NEWLINE fixtures really do carry those bytes, or
# every assertion above passes against an ordinary document.
[ "$(jq -r '.retained_resources.value[0]' < "$C0_DIR/tab.json")" = "$(printf 'bas\ttion')" ]
check "SELF-PROOF: the TAB fixture DECODES to a name carrying a real TAB" $?
[ "$(jq -r '.retained_resources.value[0]' < "$C0_DIR/nl.json")" = "$(printf 'bas\ntion')" ]
check "SELF-PROOF: the NEWLINE fixture DECODES to a name carrying a real NEWLINE" $?
[ "$(tr -cd '\t\n' < "$C0_DIR/tab.json" | wc -c)" -eq 0 ]
check "SELF-PROOF: ...and the document BYTES carry no raw control at all" $?

# ---------------------------------------------------------------------------
# CASE 34 — THE `STATED DEPLOYED` ROW. ROUND-2 FINDINGS 1 AND 2.
#
# F2 IS THE ONE THAT MATTERS, AND IT IS AN R-30 FAILURE IN E-2'S OWN
# REMEDIATION. E-2 added a third label to this section and added NO test that
# feeds `retained_resources_deployed` to report.sh at all. The reviewer
# measured the consequence directly: making the branch unreachable
# (`elif false && in_list ...`) left this suite's output BYTE-IDENTICAL, 352/2
# both runs. A branch no test can distinguish from its own absence is not
# covered, and F1 is what walked through that hole -- the read was dead code
# (`jq` on a non-JSON stream, rc=5, always empty), so the branch had never
# executed even once.
#
# THE SHAPE OF THE COVERAGE, NOT JUST ITS EXISTENCE. Asserting the severe row
# renders is NOT enough on its own: the `deliberate` label would satisfy a
# loose match, and `egress` could reach a row through the EXPLICIT branch. So
# the fixture states egress as DEPLOYED-BUT-NOT-EXPLICIT (the defaults-tier
# path, which is real -- see validation.tf's `== "level"` hatch), arm B drops
# ONLY that key and demands the row CHANGE, and the self-proof pins that the
# document never listed egress as explicit. Arms C and D pin the malformed and
# absent shapes, so the F8 banner cannot fire on every pre-E-2 state.
echo "CASE 34: the STATED DEPLOYED row is rendered, and tracks its own output key"
C34_DIR="$(o7_mktemp_d)"
c34_doc() {   # $1 = the JSON for the retained_resources_deployed ENTRY, or empty to omit it
  printf '%s' '{"retained_resources":{"sensitive":false,"type":["list","string"],"value":["bastion","egress","network"]},"retained_resources_explicit":{"sensitive":false,"type":["list","string"],"value":["bastion"]}'"${1:+,$1}"'}'
}
c34_rows() { retained_section "$(after_json "$1")" | grep -aE '^  [^ ]'; }

# ---- A: all three keys well-formed ----
c34_doc '"retained_resources_deployed":{"sensitive":false,"type":["list","string"],"value":["egress"]}' > "$C34_DIR/a.json"
OUT_C34A="$(bash scripts/report.sh "$C34_DIR/a.json" 2>&1)"; RC_C34A=$?
[ "$RC_C34A" -eq 0 ]
check "CASE 34: a document carrying retained_resources_deployed exits 0 (got $RC_C34A)" $?
ROWS_C34A="$(c34_rows "$OUT_C34A")"
grep -qE '^  egress[[:space:]]+deliberate, STATED DEPLOYED' <<< "$ROWS_C34A"
check "CASE 34: the STATED DEPLOYED row RENDERS for a stated-deployed retain" $?
grep -qE '^  bastion[[:space:]]+deliberate \(a lifecycle block was authored\)' <<< "$ROWS_C34A"
check "CASE 34: an explicit-but-not-deployed retain keeps the plain deliberate label" $?
grep -qE '^  network[[:space:]]+implied' <<< "$ROWS_C34A"
check "CASE 34: a retain that is neither explicit nor deployed is still implied" $?
# SELF-PROOF: egress is NOT in the explicit list, so its row cannot be arriving
# through the EXPLICIT branch -- which is what makes arm B's flip meaningful.
[ "$(jq -r '.retained_resources_explicit.value | index("egress") // "no"' < "$C34_DIR/a.json")" = "no" ]
check "CASE 34 SELF-PROOF: the document never lists egress as EXPLICIT" $?

# ---- B: THE FALSIFIER. Drop only that key; the row must CHANGE. ----
c34_doc '' > "$C34_DIR/b.json"
OUT_C34B="$(bash scripts/report.sh "$C34_DIR/b.json" 2>&1)"
ROWS_C34B="$(c34_rows "$OUT_C34B")"
grep -q "$P_STATED_DEPLOYED" <<< "$OUT_C34B"
[ $? -ne 0 ]
check "CASE 34: dropping retained_resources_deployed REMOVES the STATED DEPLOYED row" $?
grep -qE '^  egress[[:space:]]+implied' <<< "$ROWS_C34B"
check "CASE 34: ...and egress falls back to implied, so the label tracks that key alone" $?
grep -q "$P_UNEXPECTED_SHAPE" <<< "$OUT_C34B"
[ $? -ne 0 ]
check "CASE 34: an ABSENT deployed key raises NO banner (every pre-E-2 state is absent)" $?

# ---- C: malformed. ROUND-2 FINDING 8 -- the banner the comment claimed. ----
c34_doc '"retained_resources_deployed":{"sensitive":false,"type":"string","value":"egress"}' > "$C34_DIR/c.json"
OUT_C34C="$(bash scripts/report.sh "$C34_DIR/c.json" 2>&1)"; RC_C34C=$?
[ "$RC_C34C" -eq 0 ]
check "CASE 34: a MALFORMED deployed key still exits 0 (got $RC_C34C)" $?
grep -qF 'RETAINED (unexpected shape) — `retained_resources_deployed`' <<< "$OUT_C34C"
check "CASE 34: ...and is announced by name, as the explicit set already was" $?
grep -q 'only STATED-DEPLOYED severity is unavailable' <<< "$OUT_C34C"
check "CASE 34: ...with the consequence line naming what is LOST, not the level list" $?
[ "$(c34_rows "$OUT_C34C" | grep -acE '^  (bastion|egress|network) ')" -eq 3 ]
check "CASE 34: ...and all three levels still render, so nothing but severity is lost" $?
grep -q "$P_STATED_DEPLOYED" <<< "$OUT_C34C"
[ $? -ne 0 ]
check "CASE 34: ...and no row INVENTS the severe label from an unreadable value" $?

echo
echo "test_o07_retained: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
