#!/usr/bin/env bash
# =============================================================================
# scripts/policy.sh — the `policy` task (M-12, PRD §14 T5/T9, Tracker D-05).
#
# Evaluates `policy/*.rego` against `terraform show -json <planfile>` and FAILS
# on any violation. It reads the PLAN, not the state and not the config, which
# is what makes it a gate: PRD §13's CI job runs it directly after `plan`, so
# the guardrails are checked on exactly the change that is about to be applied.
#
# WHY `opa eval` EXITING 0 PROVES NOTHING, which is the whole reason this
# script is longer than the one-liner it replaces. `opa eval` exits 0 when:
#   * the policy directory is empty,
#   * the query names a package that does not exist (a typo),
#   * the rule is undefined for this input.
# In all three it returns a result document with an empty (or absent) value and
# reports success. A gate built on `opa eval ... && echo OK` therefore passes
# loudest exactly when it is checking nothing. M-05's `test` task hit the same
# shape one epic earlier — `terraform test` on zero test files prints
# "Success!" and exits 0 — so the defence here is the same: require the
# policies to EXIST, require opa to succeed, and read the VALUE rather than the
# exit status.
#
# THE CONTRACT WITH D-05: package `opencp.policy`, rule `deny`, a SET of
# message strings. Non-empty means violation, and the messages are the report.
#
# Usage: bash scripts/policy.sh   (PLAN_OUT=<path> to evaluate another plan)
# =============================================================================
set -uo pipefail

if [ "$#" -gt 0 ]; then
  echo "policy: FAILED — this task takes no positional arguments, but got: $*" >&2
  echo "  it evaluates the whole policy pack against the saved plan; there is" >&2
  echo "  nothing to select. Override the plan with: PLAN_OUT=<path> task policy" >&2
  exit 1
fi

_src_dir="${BASH_SOURCE[0]%/*}"
[ "$_src_dir" = "${BASH_SOURCE[0]}" ] && _src_dir="."
PROJECT_DIR="$(cd "$_src_dir/.." && pwd)" || {
  echo "policy: cannot resolve the project directory from '${BASH_SOURCE[0]}'" >&2
  exit 2
}
cd "$PROJECT_DIR" || exit 2

# globstar so `"$POLICY_DIR"/**/*.rego` recurses the way `opa eval --data`
# does, and nullglob so an empty directory yields nothing rather than the
# literal pattern. Bash builtins rather than `find`: the stub PATH the suite
# runs under carries no find, and depending on it made every policy fixture
# fail — a dependency this script does not need.
# `nullglob` AND the `[ -e "$_f" ] || continue` guards below are a
# TWO-COPIES-MASKING-EACH-OTHER pair, recorded rather than reduced:
# MEASURED, each survives its own deletion and dropping BOTH is caught
# (227/5). Either alone is sufficient; both are kept because `nullglob`
# is a shell setting a future edit could drop without noticing, and the
# per-file guard is local and obvious.
shopt -s globstar nullglob

PLAN_OUT="${PLAN_OUT:-tfplan}"
POLICY_DIR="policy"
QUERY="data.opencp.policy.deny"

# ---- the IaC binary ---------------------------------------------------------
IAC=""
if command -v terraform >/dev/null 2>&1; then IAC="terraform"
elif command -v tofu >/dev/null 2>&1; then IAC="tofu"
else
  echo "policy: FAILED — neither terraform nor tofu is on PATH, so the plan" >&2
  echo "  cannot be converted to JSON for evaluation." >&2
  exit 1
fi

# ---- preconditions ----------------------------------------------------------
if ! command -v opa >/dev/null 2>&1; then
  echo "policy: FAILED — opa is not on PATH." >&2
  echo "  install it: https://www.openpolicyagent.org/docs/latest/#running-opa" >&2
  echo "  (PRD §14 T5 also allows conftest; this task drives opa.)" >&2
  exit 1
fi
# jq IS A HARD DEPENDENCY of this script — it reads the plan document and opa's
# result with it. Unchecked, an absent jq made the run mis-diagnose as
# "'show -json' did not produce a JSON object", blaming terraform for a missing
# tool. scripts/up.sh and scripts/preflight.sh both check; this did not.
if ! command -v jq >/dev/null 2>&1; then
  echo "policy: FAILED — jq is not on PATH, and this task reads both the plan" >&2
  echo "  document and opa's result with it." >&2
  echo "  install jq, then re-run. (task preflight checks for it too.)" >&2
  exit 1
fi
if [ ! -d "$POLICY_DIR" ]; then
  echo "policy: FAILED — there is no $POLICY_DIR/ directory, so there are no" >&2
  echo "  guardrails to enforce. This task will not report success on a tree" >&2
  echo "  with nothing to check." >&2
  echo "  The policy pack is Tracker D-05's deliverable." >&2
  exit 1
fi
# NON-EMPTY, counted rather than assumed. An empty directory is the exact shape
# that makes `opa eval` return a clean result for a tree with no guarantees.
_rego_count=0
# RECURSIVELY, because that is how `opa eval --data` loads. Globbing one level
# made a mis-packaged file in policy/extra/ invisible to this check while opa
# still loaded it — MEASURED both ways: a subdirectory file with the RIGHT
# package does contribute (rc 1 on a violating plan), and with the wrong one it
# was skipped silently and the run reported OK.
for _f in "$POLICY_DIR"/**/*.rego; do
  [ -e "$_f" ] || continue
  case "$_f" in *_test.rego) continue ;; esac   # opa test's fixtures, not rules
  _rego_count=$((_rego_count + 1))
done
_test_count=0
for _f in "$POLICY_DIR"/**/*_test.rego; do
  [ -e "$_f" ] && _test_count=$((_test_count + 1))
done
# EVERY NON-TEST POLICY MUST BE IN THE PACKAGE THIS TASK QUERIES, and this is
# the sharpest hole review found. Mis-package ONE file (`opencp.policyy`, a
# single typed character) and its guardrails are silently not evaluated:
# `deny` is still defined by the surviving files, so the UNDEFINED guard never
# fires, the file count is unchanged, and the run reports "3 .rego file(s)
# found ... no violations" on a plan that violates the mis-packaged rule.
# MEASURED end-to-end with real opa 1.19.1 against the real pack. Counting
# FILES was never a proxy for counting CONTRIBUTORS.
# DERIVED FROM $QUERY rather than hardcoded, and recorded as an EQUIVALENT
# MUTANT rather than claimed as tested: replacing both lines with
# `_want_pkg="opencp.policy"` leaves the suite green, because QUERY has
# exactly one value today. The derivation is kept so the check follows QUERY
# if it ever moves — but nothing proves that, and saying otherwise would be
# the claim-without-evidence this repo keeps catching.
_want_pkg="${QUERY#data.}"          # data.opencp.policy.deny -> opencp.policy.deny
_want_pkg="${_want_pkg%.*}"         #                        -> opencp.policy
# NEWLINE-DELIMITED, not space-delimited. Built with " $_f" and read back with
# an unquoted `for _w in $_accum`, these three split on IFS: a policy file named
# `policy/net rules.rego` printed as two nonexistent paths in the very
# diagnostic an operator uses to find it. Every other path in this file is
# quoted; these were the three that were not. Read below with `while IFS= read`.
_wrong_pkg=''
_sub_deny=''
_no_deny=''
# RECURSIVELY, because that is how `opa eval --data` loads. Globbing one level
# made a mis-packaged file in policy/extra/ invisible to this check while opa
# still loaded it — MEASURED both ways: a subdirectory file with the RIGHT
# package does contribute (rc 1 on a violating plan), and with the wrong one it
# was skipped silently and the run reported OK.
for _f in "$POLICY_DIR"/**/*.rego; do
  [ -e "$_f" ] || continue
  case "$_f" in *_test.rego) continue ;; esac
  # A BUILTIN READ LOOP, no `sed` and no `grep`. Both were unverified
  # externals: this script hard-checks terraform/tofu, opa and jq and nothing
  # else, and review MEASURED what their absence does — without `grep`,
  # "these files are in opencp.policy but define no 'deny' rule ... Restore the
  # rule", naming all three real policies; without `sed`, "not in the package
  # this task evaluates ... (package=none)". Both are FALSE ACCUSATIONS against
  # a correct, committed policy pack, and both are the mis-diagnosis class this
  # script already fixed for `jq` — left standing in the sibling of the script
  # review had just cleaned of the same defect. The suite could not see it
  # because make_stubs links grep and sed into every stub PATH.
  _pkg=""
  _defines_deny=0
  while IFS= read -r _l || [ -n "$_l" ]; do
    case "$_l" in
      package[[:space:]]*)
        if [ -z "$_pkg" ]; then
          _pkg="${_l#package}"
          _pkg="${_pkg#"${_pkg%%[![:space:]]*}"}"   # ltrim
          # KEEPS THE PACKAGE PATH ONLY, and it is load-bearing: a `package`
          # line with a trailing comment is legal Rego, and without this trim
          # `_pkg` keeps the comment, matches no expected package, and the run
          # reports `(package=none)` — a FALSE ACCUSATION against a correct
          # pack, the class the grep/sed removal was made to eliminate. Review
          # found deleting it left both suites green; a fixture now carries a
          # trailing comment. (This comment and the line it describes sat at
          # column 2 inside a column-10 block after the relocation — still
          # functionally inside the `if`, but mis-indented at the one line the
          # round called load-bearing.)
          _pkg="${_pkg%%[![:alnum:]_.]*}"
        fi
        ;;
    esac
    # `[[ =~ ]]`, a BUILTIN, carrying the same ERE the old `grep -Eq` used
    # rather than a hand-translated pattern list. The first attempt at this WAS
    # a `case` pattern list, and its `deny["*` alternative left a `[` bracket
    # expression open — bash then swallowed the rest of the line into it and
    # the file stopped parsing. The regex is the thing that was already
    # reviewed; keeping it verbatim is the smaller change.
    # ONE EXPRESSION, because the second was DEAD and unfalsifiable. The old
    # `grep -Eq` carried `^[[:space:]]*deny contains ` as a second alternative
    # and the builtin rewrite kept it; review measured that DELETING IT
    # ENTIRELY leaves both suites green, and the reason is structural, not a
    # coverage gap: `deny contains msg if {` already matches the first
    # expression via its `[[:space:]]` alternative, so the second can only ever
    # fire where the first has. Derived over all five spellings —
    # `deny contains msg if {`, `deny := msg`, `deny:=msg`, `deny`,
    # `deny[msg] {` — the second matches only the first of them, which the
    # first expression also matches. Two expressions masking each other is also
    # why round 8 diagnosed "breaking the first alternative was green" one
    # level off: the survivor was the redundancy, not the fixture.
    # ANCHORED AT COLUMN 0 — a REFERENCE is not a DEFINITION. With
    # `^[[:space:]]*deny`, an indented `deny` inside ANOTHER rule's body
    # matched, so a same-package file that merely mentions `deny` was credited
    # as a contributor: a narrow re-opening of shape eight, whose own lesson
    # this file carries ("counting FILES was never a proxy for counting
    # CONTRIBUTORS"). Rego rule heads sit at column 0 under `opa fmt`, and
    # every head in this repo's pack does, so `^deny` accepts every real
    # definition and refuses the references. Raised by review; fixtured below.
    if [[ "$_l" =~ ^deny([[:space:]]|\[|:=|$) ]]; then
      _defines_deny=1
    fi
    # TWO OF THE FOUR ALTERNATIVES ARE DEFENCE IN DEPTH OVER INPUT THE PINNED
    # opa REFUSES TO LOAD, and are recorded as such rather than counted as
    # covered spellings. MEASURED on opa 1.19.1: `deny[msg] { ... }` ->
    # `rego_parse_error: 'if' keyword is required before rule body`; a bare
    # `deny` -> `rego_parse_error: var cannot be used for rule name`. Since
    # this script runs `opa test` on the pack BEFORE this loop's verdict is
    # used, neither shape can reach the gate from a real pack under v1 syntax
    # — they are reachable only with `--v0-compatible`. The `\[` and `$`
    # alternatives therefore stay for v0 packs and cost nothing, and the suite
    # exercises them against policy.sh's own parsing (with opa stubbed), which
    # is what they are: parser coverage, not evidence about real packs. Raised
    # by review, which correctly applied this suite's own standard — the one
    # used to record the cue file-half as an equivalent mutant rather than stub
    # a shape the tool never produces.
  done < "$_f"
  # SUBPACKAGES ARE LEGITIMATE. `opencp.policy.helpers`, imported and used by a
  # real deny rule, contributes — and the first version of this check rejected
  # it and advised flattening the pack. It failed closed, but wrong advice is
  # still wrong.
  # THREE OUTCOMES, not two, and the middle one is shape SEVEN. Widening this
  # check to accept `"$_want_pkg".*` fixed the helper-library false positive and
  # RE-OPENED the hole it was written to close: a `deny` rule in
  # `opencp.policy.extra` is a different rule set, so opa never folds it into
  # $QUERY — MEASURED, a firing subpackage deny gave "no violations" rc 0, and
  # `opa test` does not notice because the subpackage's own tests exercise its
  # own deny. So a subpackage is welcome as a HELPER (functions, shared data)
  # and refused the moment it defines `deny`.
  #
  # And the exact package must DEFINE deny — shape EIGHT. Gating on the file
  # merely being in the right package let a rule be renamed away
  # (`deny` -> `denyy`) while the file still counted; with its test blanked, the
  # unit-test gate passed too. "Counting FILES was never a proxy for counting
  # CONTRIBUTORS" is the lesson this file already carried, one gate earlier.
  #
  # THIS IS PER-FILE, AND THAT IS STRICTER THAN REGO REQUIRES — a deliberate
  # local convention, not a language rule. A helper library in the EXACT
  # package (functions, shared data, no deny of its own) is valid Rego and D-05
  # does not exclude it; this check refuses it. The alternative — requiring
  # only that SOMEWHERE in the package a deny exists — cannot see shape eight
  # at all in a multi-file pack, which is the hole it was written to close. So
  # the strictness stays and the failure text names the escape hatch instead:
  # a helper belongs in a SUBPACKAGE, which this task already accepts (the
  # branch below) and opa still loads. Raised by review; the trade is recorded
  # rather than silently taken.
  case "$_pkg" in
    "$_want_pkg")
      [ "$_defines_deny" = "1" ] \
        || _no_deny="$_no_deny$_f\n" ;;
    "$_want_pkg".*)
      [ "$_defines_deny" = "0" ] \
        || _sub_deny="$_sub_deny$_f (package=$_pkg)\n" ;;
    *) _wrong_pkg="$_wrong_pkg$_f (package=${_pkg:-none})\n" ;;
  esac
done
if [ -n "$_sub_deny" ]; then
  echo "policy: FAILED — these files define a 'deny' rule in a SUBPACKAGE, so" >&2
  echo "  opa never folds it into $QUERY and the rule is silently skipped:" >&2
  printf '%b' "$_sub_deny" | while IFS= read -r _w; do
    [ -n "$_w" ] && echo "    - $_w" >&2
  done
  echo "  A subpackage is fine for HELPERS (functions, shared data); a deny rule" >&2
  echo "  has to live in $_want_pkg itself to be evaluated." >&2
  exit 1
fi
if [ -n "$_no_deny" ]; then
  echo "policy: FAILED — these files are in $_want_pkg but define no 'deny'" >&2
  echo "  rule, so they contribute nothing to $QUERY:" >&2
  printf '%b' "$_no_deny" | while IFS= read -r _w; do
    [ -n "$_w" ] && echo "    - $_w" >&2
  done
  echo "  That is what a renamed rule looks like from here (deny -> denyy" >&2
  echo "  compiles cleanly and opa check does not care). Restore the rule." >&2
  echo "  IF THIS FILE IS A HELPER — functions or shared data used BY a deny" >&2
  echo "  rule rather than being one — it is valid Rego and this gate is being" >&2
  echo "  stricter than D-05 requires. Move it to a SUBPACKAGE of $_want_pkg" >&2
  echo "  (e.g. $_want_pkg.helpers), which this task accepts and opa still" >&2
  echo "  loads; or take it out of $POLICY_DIR/ if it is not policy code." >&2
  exit 1
fi
if [ -n "$_wrong_pkg" ]; then
  echo "policy: FAILED — these policy files are not in the package this task" >&2
  echo "  evaluates ($_want_pkg), so their rules would be silently skipped:" >&2
  printf '%b' "$_wrong_pkg" | while IFS= read -r _w; do
    [ -n "$_w" ] && echo "    - $_w" >&2
  done
  echo "  opa would still answer $QUERY from the OTHER files and report no" >&2
  echo "  violations — a green gate over rules nobody ran. Move them into" >&2
  echo "  $_want_pkg, or take them out of $POLICY_DIR/." >&2
  exit 1
fi

if [ "$_rego_count" -eq 0 ]; then
  echo "policy: FAILED — $POLICY_DIR/ contains no policies (excluding" >&2
  echo "  *_test.rego), so this task would evaluate nothing and pass." >&2
  echo "  A policy gate that reports success with no policies is worse than no" >&2
  echo "  gate: it states a guarantee nobody is checking. (D-05)" >&2
  exit 1
fi
# ---- the policies' OWN unit tests -------------------------------------------
# PRD §14 T5 says the pack is "unit-tested with `opa test`" and T8 requires it;
# until now NOTHING in the repo ran it. `.pre-commit-config.yaml` runs `opa
# check`, which only COMPILES — and that is the gap: rename one rule
# `deny` -> `denyy` and `opa check` still exits 0, the package check still
# passes (the package is right), the file count is unchanged, and `deny` stays
# defined by the other files so the UNDEFINED guard never fires. The run then
# reports "no violations" on a plan that violates the renamed rule. MEASURED
# against real opa 1.19.1: `opa check` rc 0, `opa test` rc 2 with FAIL 2/8.
#
# So the pack's own tests are a GATE here, not a nicety: they are what notices
# a rule that has stopped being wired to the name this task queries. Run BEFORE
# the plan is touched, because a pack that fails its own tests should not be
# evaluated against anything.
#
# NOT the only place they run, as of M-12: `scripts/test.sh` runs the same
# `opa test` as its own layer — a LOCAL decision, not the PRD's: T5 assigns the
# pack to the `policy` task and T8 is a Coverage/DoD bullet that names no task. An
# earlier version of this comment and of the failure text below both said "the
# only check in this repo", written before that layer existed and left standing
# in the same change that falsified it. Both gates are wanted: `task test` runs
# it without a plan, `task policy` refuses to evaluate a plan against a pack
# that fails it.
if [ "$_test_count" -gt 0 ]; then
  echo "policy: opa test $POLICY_DIR   (the pack's own unit tests, PRD §14 T5/T8)"
  # AND IT MUST HAVE RUN SOMETHING. `opa test` on a pack whose rules are not
  # named `test_*` exits 0 PRINTING NOTHING — MEASURED: rename them to `zz_*`
  # and the gate certified itself green having executed zero cases. That is
  # character-for-character the `terraform test` "Success! 0 passed" trap this
  # file's own header cites as its reason to exist, reproduced inside the gate
  # written to close it. Counting test FILES was the same proxy mistake the
  # rego-count made one gate earlier, one level down.
  if ! OPA_TEST_OUT="$(opa test "$POLICY_DIR" 2>&1)"; then
    echo "$OPA_TEST_OUT" >&2
    echo "policy: FAILED — the policy pack does not pass its own unit tests." >&2
    echo "  These are what notices a rule which has" >&2
    # 'opa check' in SINGLE quotes: backticks inside a double-quoted string are
    # command substitution, so this line actually RAN `opa check` with no
    # arguments and dumped its usage into the operator's failure diagnosis.
    # Shipped in the previous round's fix; invisible to the suite because opa
    # is a stub there.
    echo "  stopped contributing to $QUERY — 'opa check' compiles a renamed" >&2
    echo "  rule happily." >&2
    echo "  Fix policy/*_test.rego or the rules before evaluating a plan." >&2
    exit 1
  fi
  # PASS: N/N with N > 0, read from opa's own summary line.
  # BUILTIN, for the same reason: `sed`'s absence made _pass_n empty, which
  # this script reads as "opa test ran ZERO test cases" — a false diagnosis
  # that fails the gate and blames the policy pack.
  _pass_n=""
  while IFS= read -r _l || [ -n "$_l" ]; do
    if [[ "$_l" =~ ^PASS:[[:space:]]*([0-9]+)/ ]]; then
      _pass_n="${BASH_REMATCH[1]}"
    fi
  done <<< "$OPA_TEST_OUT"
  if [ -z "$_pass_n" ] || [ "$_pass_n" -eq 0 ] 2>/dev/null; then
    printf '%s\n' "$OPA_TEST_OUT" >&2
    echo "policy: FAILED — opa test ran ZERO test cases in $POLICY_DIR/." >&2
    echo "  It exits 0 and prints nothing when no rule is named test_*, so this" >&2
    echo "  would otherwise read as a passing test suite. A pack that tests" >&2
    echo "  nothing cannot vouch for rules that have stopped contributing." >&2
    exit 1
  fi
  echo "policy: opa test OK ($_pass_n case(s) passed)"
else
  echo "policy: WARNING — no *_test.rego in $POLICY_DIR/, so the pack has no unit" >&2
  echo "  tests. A rule renamed away from $QUERY would not be noticed by anything" >&2
  echo "  here (PRD §14 T5/T8 expect them)." >&2
fi


if [ ! -f "$PLAN_OUT" ]; then
  echo "policy: FAILED — the saved plan \"$PLAN_OUT\" does not exist, and this" >&2
  echo "  task evaluates the PLAN rather than the configuration." >&2
  echo "  run: task plan        (then: task policy)" >&2
  echo "  or point at another plan with: PLAN_OUT=<path> task policy" >&2
  exit 1
fi

# ---- the plan, as JSON ------------------------------------------------------
# Captured rather than piped: a pipeline would take its status from opa and a
# failed `show` would arrive as an empty document that evaluates clean. stderr
# is left alone so terraform's own error reaches the operator.
echo "policy: $IAC show -json $PLAN_OUT | opa eval --data $POLICY_DIR '$QUERY'"
SHOW_JSON="$("$IAC" show -json "$PLAN_OUT")"
SHOW_RC=$?
if [ "$SHOW_RC" -ne 0 ]; then
  echo "policy: FAILED — '$IAC show -json $PLAN_OUT' exited $SHOW_RC (see above)." >&2
  echo "  the plan file may be from a different configuration or corrupt." >&2
  exit 1
fi
if ! jq -e 'type == "object"' <<<"$SHOW_JSON" >/dev/null 2>&1; then
  echo "policy: FAILED — '$IAC show -json' did not produce a JSON object, so" >&2
  echo "  there is nothing the policies can be evaluated against." >&2
  exit 1
fi
# AND IT HAS TO BE A PLAN. `show -json` accepts a STATE file too and exits 0,
# printing a document with no `configuration` and no `planned_values` — which
# then evaluates to zero violations and reports success. Measured: a state file
# yields `{"format_version":"1.0", ...}` and sails through. Guarding on the
# object check alone made "PLAN_OUT=terraform.tfstate task policy" a green gate
# over nothing, which is this task's whole failure mode.
if ! jq -e 'has("configuration") or has("planned_values")' <<<"$SHOW_JSON" >/dev/null 2>&1; then
  echo "policy: FAILED — \"$PLAN_OUT\" is not a PLAN. '$IAC show -json' read it" >&2
  echo "  (a state file is also accepted there), but the result carries neither" >&2
  echo "  'configuration' nor 'planned_values', so it cannot be a saved plan." >&2
  echo "  These guardrails evaluate the PLAN. run: task plan" >&2
  exit 1
fi

# ---- evaluate ---------------------------------------------------------------
# `--stdin-input` IS THE ARGUMENT THAT MAKES THE PLAN THE INPUT. Without it opa
# evaluates with NO input document: `deny` matches nothing, the set is empty,
# and the run reports no violations on a plan that violates the pack —
# MEASURED, rc 0. Feeding the document on stdin is not the same as telling opa
# to READ it as input, and only the second is load-bearing. `--format=json` is
# equally structural: everything below parses that shape.
OPA_OUT="$(opa eval --format=json --data "$POLICY_DIR" --stdin-input "$QUERY" \
           <<<"$SHOW_JSON" 2>&1)"
OPA_RC=$?
if [ "$OPA_RC" -ne 0 ]; then
  echo "$OPA_OUT" >&2
  echo "policy: FAILED — opa exited $OPA_RC. That is a broken policy pack or a" >&2
  echo "  bad query, NOT a clean result: a non-zero opa is never 'no violations'." >&2
  exit 1
fi

# THE VALUE, NOT THE EXIT STATUS. An undefined rule yields `result: []` — no
# expressions at all — which is indistinguishable from "no violations" unless
# the two are told apart deliberately. They are, here: a missing result means
# the query matched nothing, which means the policies are not wired to the
# package this task queries.
# UNDEFINED, IN THE SHAPE REAL opa ACTUALLY PRODUCES. Measured against opa
# 1.19.1: an undefined query and an empty `--data` directory BOTH return the
# bare document `{}` with rc 0 — not `{"result":[]}`, which is what an earlier
# version of this script guarded and what the suite's stub emitted. The
# consequence was that the informative diagnosis below was unreachable in
# practice and the run exited on a generic "no result document" line instead.
# Both shapes are one condition now, because to an operator they are one
# situation: the query matched nothing.
if ! jq -e 'has("result") and (.result | length > 0)' <<<"$OPA_OUT" >/dev/null 2>&1; then
  echo "policy: FAILED — $QUERY is UNDEFINED against this plan." >&2
  echo "  opa exits 0 and returns an empty document for an undefined query, so" >&2
  echo "  this would otherwise read as 'no violations'. It means the policies" >&2
  echo "  in $POLICY_DIR/ do not define that rule set — check the package name" >&2
  echo "  (D-05 uses opencp.policy)." >&2
  exit 1
fi

# THE VALUE MUST BE A SET, and this is the sharpest edge in the whole task.
# D-05's contract is `deny contains msg` — a partial rule, so the value is an
# ARRAY of message strings. Write `deny := msg` instead (a complete rule, one
# token different, valid Rego, compiles clean) and the value is a bare STRING.
# An earlier version counted with `[.value[]?]`, whose `?` silently swallows a
# non-array — MEASURED: a firing complete-rule deny reported
# "no violations", rc 0, while opa's own result document contained the denial
# message. A policy gate that reports clean while holding the denial in its
# hand is the exact thing this file is written to prevent, so the shape is
# asserted rather than coerced.
if ! jq -e '[.result[].expressions[].value] | all(type == "array")' <<<"$OPA_OUT" >/dev/null 2>&1; then
  echo "policy: FAILED — $QUERY did not evaluate to a SET of messages." >&2
  echo "  D-05's contract is a PARTIAL rule: 'deny contains msg if { ... }'." >&2
  echo "  A complete rule ('deny := msg') yields a single value instead, which" >&2
  echo "  cannot be counted and must not be read as an empty result." >&2
  echo "  opa returned: $(jq -c '[.result[].expressions[].value]' <<<"$OPA_OUT" 2>/dev/null)" >&2
  exit 1
fi

DENIALS="$(jq -r '[.result[].expressions[].value[]] | .[]' <<<"$OPA_OUT" 2>/dev/null)"
# COUNTED IN jq, NOT IN BASH. The bash loop filtered empty lines, so a rule
# yielding `msg := ""` returned [""] and was counted as ZERO — "no violations"
# on a firing rule (measured with real opa). The same line-counting also
# inflated the count for any message containing a newline. jq counts the SET;
# the loop below only prints.
DENY_COUNT="$(jq -r '[.result[].expressions[].value[]] | length' <<<"$OPA_OUT" 2>/dev/null)"
# UNREACHABLE, AND RECORDED AS SUCH: the `all(type == "array")` check above
# guarantees the jq extraction yields a number, so this default never
# fires — MEASURED, removing it leaves the suite green. Kept because an
# empty DENY_COUNT would make the comparison below a syntax error rather
# than a verdict, which is the worst way for a gate to fail.
[ -n "$DENY_COUNT" ] || DENY_COUNT=0

if [ "$DENY_COUNT" -gt 0 ]; then
  echo "policy: FAILED — $DENY_COUNT policy violation(s) in $PLAN_OUT:" >&2
  while IFS= read -r _d; do
    echo "  - ${_d:-(empty message — the rule fired with no text)}" >&2
  done <<<"$DENIALS"
  echo "  These are guardrails on the PLAN (PRD §14 T5). Fix the input or the" >&2
  echo "  configuration and re-run: task plan && task policy" >&2
  exit 1
fi

# The count means what it says now, and it took three tries to get there. Every
# non-test .rego has been checked to be in the queried package AND to define a
# `deny` rule there, so these files do contribute. Counting files PRESENT was
# wrong twice over: a mis-packaged file inflated it (shape five), and so did a
# file whose rule had been renamed away or which defined deny only in a
# subpackage (shapes seven and eight) — each adding to the figure while adding
# no guardrail.
echo "policy: OK — $_rego_count .rego file(s) found in $POLICY_DIR/, evaluated against $PLAN_OUT: no violations."
