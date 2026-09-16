#!/usr/bin/env bash
# =============================================================================
# scripts/test.sh — the `test` task (M-05, PRD §14 T1/T2/T9).
#
# Runs the two gated test layers and reports ONE aggregate verdict:
#   1. the native `terraform test` suite (tests/*.tftest.hcl, mock_provider)
#   2. every shell suite in tests/test_*.sh
# T3 (Terratest) is NOT here: it needs real Azure credentials and a scratch
# subscription (PRD.md:339), so it lives behind `task test:integration`.
#
# WHY THE EXIT CODE OF `terraform test` IS NOT SUFFICIENT ON ITS OWN, and this
# script counts files and passing runs as well:
#   - with ZERO `.tftest.hcl` files present, `terraform test` prints
#     "Success! 0 passed, 0 failed." and exits **0** (verified directly on
#     Terraform v1.15.8, the version on this machine — an earlier version of
#     this line said "1.14.x", which was a non-derived numeric claim in a
#     comment and simply wrong; the BEHAVIOUR was reproduced independently).
#     A gate that goes green when its tests are deleted is
#     worse than no gate: `task test` is what T9 puts in front of `plan`/`up`,
#     so a vacuous green here authorises an apply.
#   - the same is true one step in: files present but no run reported passing.
# Both are therefore hard failures with their own message.
#
# WHY EVERY SUITE RUNS EVEN AFTER ONE FAILS: `set -e`-style early exit would
# make the report depend on suite ORDER, and hide every failure after the
# first. This is the same skip-after-failure trap that `terraform test` itself
# has WITHIN a file (CLAUDE.md / R-26) and which has already produced two
# false-green claims in this repo; there is no reason to reproduce it at the
# runner level. Suites are independent processes, so nothing forces it.
#
# WHY EVERY SUITE IS RUN UNDER `timeout`: T9 is a CI gate. One suite blocking
# on a network read that never returns would hang the pipeline indefinitely
# with no diagnostic. A bounded failure naming the suite is always better.
# Override with TEST_SUITE_TIMEOUT (seconds).
#
# ============================ THE RECURSION GUARD ============================
# tests/test_m05_tasks.sh is itself a `tests/test_*.sh` suite, so `task test`
# runs it, and what it exercises is THIS script. It does that in throwaway
# scratch trees under `env -i` (which drops the guard), never by re-invoking
# the real runner — but the guard exists so that ANY future suite which reaches
# the real runner terminates immediately rather than forking without bound.
#
# This is not hypothetical. An earlier attempt at M-05 proved the guard by
# having a scratch suite re-invoke the runner; the mutation battery then
# removed the guard to show it was load-bearing, and the pair became a fork
# bomb — 1519 `bash` + 760 `timeout` processes, which exhausted this 3.8GiB
# swapless VM and had the kernel OOM killer take out the editor, the ssh
# session scope, and (sharing that scope) the multipass sshfs client, breaking
# the project mount. Three times.
#
# `timeout` cannot save you from that, but NOT for the reason an earlier
# version of this comment gave. It said `timeout` "signals only its direct
# child", which is FALSE as stated: GNU `timeout` runs the command in its OWN
# PROCESS GROUP and signals the GROUP, so descendants ARE killed —
# `--foreground` is the flag that opts OUT of that, and this script does not
# use it. Measured rather than assumed: CASE 9 in tests/test_m05_tasks.sh and
# CASE 24 in tests/test_m05_tasks.sh each leave a `sleep 300` grandchild
# behind a killed `bash`, and after a run there are ZERO leftover sleeps with
# `pids.current` back at its idle value.
#
# The real reason it cannot help is RECURSION, not signal scope: each nested
# invocation of this runner starts its OWN `timeout` processes in their own
# groups, so killing any one group does nothing about the levels still
# spawning. A bound on one suite is not a bound on unbounded re-entry.
#
# So the guard is the only thing between a nested invocation and that outcome,
# which is why it is checked before anything else here and why it is
# EXPORTED — a guard the child cannot see is not a guard.
# =============================================================================
set -uo pipefail

if [ -n "${OPENCP_TEST_RUNNING:-}" ]; then
  echo "test: REFUSING to run recursively — OPENCP_TEST_RUNNING is already set." >&2
  echo "  scripts/test.sh is running inside a test suite that scripts/test.sh" >&2
  echo "  started. Nesting the runner inside its own suites forks without" >&2
  echo "  bound; see the recursion-guard note in this script's header." >&2
  echo "  If you are testing the runner itself, invoke it in a scratch tree" >&2
  echo "  with the variable cleared (env -u OPENCP_TEST_RUNNING)." >&2
  exit 1
fi
export OPENCP_TEST_RUNNING=1

_src_dir="${BASH_SOURCE[0]%/*}"
[ "$_src_dir" = "${BASH_SOURCE[0]}" ] && _src_dir="."
PROJECT_DIR="$(cd "$_src_dir/.." && pwd)" || {
  echo "test: cannot resolve the project directory from '${BASH_SOURCE[0]}'" >&2
  exit 2
}
cd "$PROJECT_DIR" || exit 2

SUITE_TIMEOUT="${TEST_SUITE_TIMEOUT:-900}"

# ---- scope ------------------------------------------------------------------
# The DEFAULT is the full gate, and that default is deliberate: two suites
# (test_backend.sh, test_install.sh) reach the provider registry, and a review
# of an earlier attempt MEASURED the aggregate flipping between 2-of-7-red and
# 7-of-7-green on an unmodified tree purely on registry availability. The
# hermetic subset exists so an operator can get a fast, deterministic signal —
# but it is NOT the gate, so it must be asked for explicitly, it announces the
# fact, and it lists what it left out rather than quietly shortening the run.
SCOPE="${TEST_SCOPE:-full}"
NETWORK_SUITES="test_backend.sh test_install.sh"
case "$SCOPE" in
  full | hermetic) : ;;
  *)
    echo "test: FAILED — TEST_SCOPE='$SCOPE' is not recognised." >&2
    echo "  use TEST_SCOPE=full (the default, and the gate) or TEST_SCOPE=hermetic" >&2
    exit 1
    ;;
esac

# ---- the IaC binary ---------------------------------------------------------
IAC=""
if command -v terraform >/dev/null 2>&1; then IAC="terraform"
elif command -v tofu >/dev/null 2>&1; then IAC="tofu"
else
  echo "test: FAILED — neither terraform nor tofu is on PATH." >&2
  echo "  install terraform (https://developer.hashicorp.com/terraform/install)" >&2
  echo "  or tofu (https://opentofu.org/docs/intro/install/), then re-run." >&2
  exit 1
fi
echo "test: using $IAC ($(command -v "$IAC"))"
if [ "$SCOPE" = "hermetic" ]; then
  echo "test: TEST_SCOPE=hermetic — this is NOT the full gate; network-dependent"
  echo "      suites are excluded and reported as EXCLUDED below."
fi

# `timeout` is coreutils and effectively always present, but its absence must
# not silently drop the bound — an unbounded CI hang is exactly what it guards.
TIMEOUT_BIN=""
if command -v timeout >/dev/null 2>&1; then TIMEOUT_BIN="timeout"
else
  echo "test: WARNING — 'timeout' is not on PATH, so suites run UNBOUNDED." >&2
  echo "  a hanging suite will hang this run; install coreutils to bound it." >&2
fi

# ---- providers must be initialised -----------------------------------------
# `terraform test` needs providers: on an uninitialised tree it fails with its
# own "Module not installed ... Run terraform init" (verified). scripts/validate.sh
# fails early on this and points at the repo's own tasks rather than relaying
# that message; this gate had the same operator-facing gap one gate over, which
# is precisely what M-04's row makes a point of avoiding.
#
# Guarded on `.terraform/` and deliberately NOT on `.terraform.lock.hcl`: the
# lock is committed (a hard rule), so it exists on every fresh clone and proves
# a provider PIN rather than an INIT — the dead check M-01's review found.
if [ ! -d ".terraform" ]; then
  echo "test: FAILED — providers are not initialised (no .terraform/), so" >&2
  echo "  '$IAC test' cannot run." >&2
  echo "  run: task install   (providers from the committed lock)" >&2
  echo "  or:  task init      (providers + the configured backend)" >&2
  exit 1
fi

ROWS=()
# `printf -v`, not `$(printf …)`: the command-substitution form FORKED once per
# summary row, the last external fork left in the reporting path. Under memory
# pressure on this VM a failed fork yields an EMPTY row — one summary line
# silently missing while everything else passes — and review flagged that as the
# best candidate for a single unreproduced red run of this suite — the
# EXCLUDED row of CASE 12 in tests/test_m05_tasks.sh absent, 59/1.
# Neither of us reproduced it and neither of us claims this is the
# mechanism; the fork is removable for free and its removal
# matches this script's own no-externals principle, so it goes either way.
row() { local _r; printf -v _r '  %-42s %s' "$1" "$2"; ROWS+=("$_r"); }

failed=0
passed=0
counted=0
# EXCLUDED suites are counted in `counted` but are neither passed nor failed, so
# without this the totals read "4 suite(s), 2 passed, 0 failed" and two suites
# appear to have vanished. Reported explicitly instead.
excluded=0

# ---- layer 1: the native suite ---------------------------------------------
NATIVE_FILES=(tests/*.tftest.hcl)
[ -e "${NATIVE_FILES[0]}" ] || NATIVE_FILES=()
NATIVE_COUNT="${#NATIVE_FILES[@]}"
NATIVE_LABEL="tests/*.tftest.hcl (native)"
counted=$((counted + 1))

if [ "$NATIVE_COUNT" -eq 0 ]; then
  echo "test: [native] FAILED — no native test files (tests/*.tftest.hcl)." >&2
  echo "  '$IAC test' exits 0 and prints 'Success! 0 passed, 0 failed.' on an" >&2
  echo "  empty suite, so this is checked here rather than trusted to it." >&2
  row "$NATIVE_LABEL" "FAIL"
  failed=$((failed + 1))
else
  echo "test: [native] $IAC test  ($NATIVE_COUNT test file(s))"
  # STREAMED AND CAPTURED AND rc-bearing, with no external utility at all.
  # The native suite takes minutes, so its output has to appear as it happens
  # (`$(...)` would withhold it to the end); the passing-run count has to be
  # read back out of the summary line; and the exit status has to survive.
  # The usual `| tee "$(mktemp)"` gets all three — at the cost of mktemp, tee,
  # cat and rm, and a pipeline whose rc must come from PIPESTATUS. This does it
  # with a read loop over a process substitution instead, and recovers the
  # status by having the substitution PRINT it on a final sentinel line, since
  # process substitution discards the exit code. Builtins only.
  #
  # That is not gold-plating. The suite that tests this script runs it on a
  # STUB-ONLY PATH so that `command -v terraform` is fully controlled (adding
  # /usr/bin would let the real terraform win, making the tofu-only case
  # untestable). Every external utility named here therefore has to be
  # symlinked into that PATH, and one that is missing fails as
  # "cat: command not found" — a symptom `command -v` cannot see and which
  # reads like a bug in the runner. Fewer externals is a smaller harness
  # surface, and these were the last four.
  # NATIVE_RC starts UNDETERMINED, never 0. A default of 0 here was a measured
  # FALSE GREEN: if the command's final output line carries no trailing
  # newline, the sentinel is CONCATENATED onto it, so a prefix match never
  # fires and a FAILING native run was reported PASS with the gate exiting 0 —
  # reproduced with a stub printing "Failure! 100 passed, 24 failed." unterminated.
  # That is this script's own stated failure mode (see the header) in its worst
  # direction, since T9 puts `task test` in front of `plan`/`up`.
  #
  # Three changes make it robust rather than merely less likely:
  #   - the sentinel is matched ANYWHERE in the line and the line is SPLIT at
  #     it, so an unterminated final line is still both surfaced and stripped;
  #   - `|| [ -n "$_line" ]` processes a final line with no newline, which the
  #     read loop would otherwise discard entirely;
  #   - an undetermined status is a hard FAILURE, not a pass. "No evidence"
  #     must fail here for exactly the reason that
  #     CASE 22 in tests/test_m05_tasks.sh exists.
  NATIVE_RC="__undetermined__"
  NATIVE_OUT=""
  _emit() {   # one line of native output: to the operator AND to the buffer
    printf '%s\n' "$1"
    NATIVE_OUT+="$1"$'\n'
  }
  while IFS= read -r _line || [ -n "$_line" ]; do
    case "$_line" in
      *__OPENCP_RC__*)
        _pre="${_line%%__OPENCP_RC__*}"
        [ -n "$_pre" ] && _emit "$_pre"
        NATIVE_RC="${_line##*__OPENCP_RC__}"
        continue
        ;;
    esac
    _emit "$_line"
  done < <(
    if [ -n "$TIMEOUT_BIN" ]; then
      "$TIMEOUT_BIN" "$SUITE_TIMEOUT" "$IAC" test 2>&1
    else
      "$IAC" test 2>&1
    fi
    printf '__OPENCP_RC__%s\n' "$?"
  )
  # `N passed` off terraform's own summary ("Success! 124 passed, 0 failed.").
  # The LAST match wins: with -verbose the per-run lines come first.
  NATIVE_PASSED=0
  while IFS= read -r _line; do
    if [[ "$_line" =~ ([0-9]+)[[:space:]]+passed ]]; then
      NATIVE_PASSED="${BASH_REMATCH[1]}"
    fi
  done <<< "$NATIVE_OUT"

  case "$NATIVE_RC" in
    '' | *[!0-9]*)
      echo "test: [native] FAILED — could not determine $IAC test's exit status." >&2
      echo "  the runner recovers it from a sentinel line appended to the run's" >&2
      echo "  output; that sentinel was not found, so the result is UNKNOWN." >&2
      echo "  an unknown result must fail: this gate stands in front of plan/up." >&2
      row "$NATIVE_LABEL" "UNKNOWN"
      failed=$((failed + 1))
      NATIVE_RC=""
      ;;
  esac
  if [ -z "$NATIVE_RC" ]; then
    : # already reported as UNKNOWN above
  elif [ "$NATIVE_RC" -eq 124 ] && [ -n "$TIMEOUT_BIN" ]; then
    echo "test: [native] TIMED OUT after ${SUITE_TIMEOUT}s." >&2
    echo "  raise the bound with TEST_SUITE_TIMEOUT=<seconds> if this is expected." >&2
    row "$NATIVE_LABEL" "TIMED OUT"
    failed=$((failed + 1))
  elif [ "$NATIVE_RC" -ne 0 ]; then
    echo "test: [native] FAILED — see the run output above." >&2
    row "$NATIVE_LABEL" "FAIL"
    failed=$((failed + 1))
  elif [ "$NATIVE_PASSED" -eq 0 ]; then
    # Files exist and the command succeeded, yet nothing ran: every run skipped,
    # or every file is empty of runs. Distinct from the zero-files case above,
    # and equally vacuous as a gate.
    echo "test: [native] FAILED — $IAC test exited 0 but reported no passing runs." >&2
    echo "  $NATIVE_COUNT test file(s) are present, so this is a real signal:" >&2
    echo "  either every run was skipped or the files declare no runs at all." >&2
    row "$NATIVE_LABEL" "FAIL"
    failed=$((failed + 1))
  else
    echo "test: [native] OK — $NATIVE_PASSED passing run(s)"
    row "$NATIVE_LABEL" "PASS"
    passed=$((passed + 1))
  fi
fi

# ---- layer 2: the Rego pack's own unit tests (PRD §14 T8) -------------------
# IT GETS A ROW AND IS COUNTED, like the native layer. Review found it gated on
# but unreported: it can independently fail the whole run, yet `test: summary`
# read "13 suite(s), 13 passed" with no line for it — an operator reading the
# table would not know it had run, or that it was what failed. The verdict line
# named it (CASE 13b) and the table did not. "suite(s)" already covers the
# native layer, which is not a shell suite either.
OPA_LABEL="policy/*_test.rego (opa test)"
# RUNNING THE PACK'S UNIT TESTS HERE IS A LOCAL DECISION, labelled as one — the
# same way `check_refs` in `lint` is. PRD §14 T5 says the Rego pack is "Run in
# the `policy` task; unit-tested with `opa test`", and T8 is a Coverage/DoD
# bullet ("Rego policies have `opa test` cases") that assigns the work to no
# task at all. An earlier version of this comment said "T8 puts unit tests in
# the TEST layer", which the PRD does not say. The DECISION stands on its own
# reasons (below); it just is not the PRD's.
#
# Until M-12 nothing in this repo ran
# `opa test` at all: `.pre-commit-config.yaml` runs `opa check`, which only
# COMPILES. The gap that exposed was concrete — rename a rule `deny` -> `denyy`
# and `opa check` still exits 0 while the guardrail silently stops applying.
#
# `scripts/policy.sh` also runs these, deliberately: T5 says "Run in the
# `policy` task; unit-tested with `opa test`". But `policy` needs a saved plan
# and Azure-shaped inputs, so on a fresh clone or in a pre-plan CI stage it
# never gets there. Here they are credential-free, which is where a unit test
# belongs. Two homes, one cheap and always reachable.
#
# "UNCONDITIONAL" is what an earlier version of this comment claimed, and it was
# not true of the code beneath it: both the missing-opa and the missing-policy/
# arms left OPA_TEST_RC=0, so `task test` said "all suites passed" with the T8
# layer never run. Both are failures now, so the word is earned rather than
# asserted. (`scripts/policy.sh` still SKIPS with a warning when the pack has no
# *_test.rego at all — deliberately different: that is a pack with nothing to
# run, not a layer that failed to run, and the Taskfile said "unconditionally"
# about that one too. Corrected there.)
OPA_TEST_RC=0
if [ ! -d policy ]; then
  # A MISSING PACK IS A FAILED LAYER, not an absent one. `[ -d policy ]` guarding
  # the whole block meant pointing it at a directory that does not exist scored
  # a clean 122/0 — the gate certifying itself green for the one reason it
  # could never detect. policy/ is D-05's deliverable and is committed; if it is
  # gone, T8 checked nothing.
  echo "test: FAILED — there is no policy/ directory, so the Rego unit-test" >&2
  echo "  layer (PRD §14 T8) ran nothing. It is Tracker D-05's deliverable and" >&2
  echo "  is committed; restore it." >&2
  OPA_TEST_RC=1
elif command -v opa >/dev/null 2>&1; then
  echo "test: opa test policy/   (the Rego pack's own unit tests, PRD §14 T8)"
  if OPA_OUT="$(opa test policy 2>&1)"; then
    # PASS: N/N WITH N > 0. `opa test` exits 0 printing NOTHING when no rule is
    # named test_* — measured — so "it exited 0" is the same empty assurance
    # `terraform test` gives on a tree with no test files, which this very
    # script already guards against for the native layer.
    # BUILTIN, matching :252's `[[ =~ ]]` on the native summary. It was one
    # `sed` — the file's only external in this region, and the region whose own
    # comment justifies a whole process-substitution construction with
    # "Builtins only ... these were the last four". M-12 briefly falsified that
    # claim in the same file that makes it, by adding a `sed` here; removing it
    # again made the claim TRUE, not retired. DERIVED: zero word-boundary
    # matches for sed/awk/cut/tr/wc outside comments in this file. The row's
    # wording ("retiring that file's own falsified claim") was wrong about
    # which way it went, and review caught the two comments disagreeing. Its absence made `_opa_pass` empty, which
    # this script reads as "ran ZERO cases" — a false diagnosis failing the
    # whole gate, and the reason tests/test_m05_tasks.sh had to add `sed` to
    # link_utils (a symptom, not a cure).
    _opa_pass=""
    while IFS= read -r _oline || [ -n "$_oline" ]; do
      if [[ "$_oline" =~ ^PASS:[[:space:]]*([0-9]+)/ ]]; then
        _opa_pass="${BASH_REMATCH[1]}"
      fi
    done <<< "$OPA_OUT"
    if [ -z "$_opa_pass" ] || [ "$_opa_pass" -eq 0 ] 2>/dev/null; then
      printf '%s\n' "$OPA_OUT"
      echo "test: FAILED — opa test ran ZERO cases in policy/." >&2
      OPA_TEST_RC=1
    else
      echo "test: opa test OK ($_opa_pass case(s) passed)"
    fi
  else
    printf '%s\n' "$OPA_OUT"
    echo "test: FAILED — the Rego policy pack does not pass its own unit tests." >&2
    OPA_TEST_RC=1
  fi
else
  # ABSENT opa IS A FAILURE, not a skip. Leaving OPA_TEST_RC=0 here made
  # `task test` exit 0 with the T8 layer never run — the opposite of what
  # scripts/policy.sh does with the same missing tool, and the opposite of the
  # principle scripts/lint.sh states — that no gate silently PASSES when its
  # tool is absent, an absent tool being a failure and never a skip. The
  # earlier version QUOTED that as "None of the three is skipped when its tool
  # is absent", a sentence `grep -rn` finds nowhere in the tree except inside
  # the quotation: it was reworded in the Taskfile without grepping for the
  # copy — R-30's own rule, missed — and it was substantively wrong of lint.sh
  # too, where `.yamllint`, `check_refs.py` and `python3` each disable their
  # own gate rather than being unskippable.
  echo "test: FAILED — opa is not on PATH, so policy/*_test.rego did not run." >&2
  echo "  That is a coverage gap, not a pass (PRD §14 T8). Install opa." >&2
  OPA_TEST_RC=1
fi

counted=$((counted + 1))
if [ "$OPA_TEST_RC" -eq 0 ]; then
  row "$OPA_LABEL" "PASS"
  passed=$((passed + 1))
else
  row "$OPA_LABEL" "FAIL"
  failed=$((failed + 1))
fi

# ---- layer 3: the shell suites ---------------------------------------------
SHELL_SUITES=(tests/test_*.sh)
[ -e "${SHELL_SUITES[0]}" ] || SHELL_SUITES=()

is_network_suite() {
  local candidate="$1" n
  for n in $NETWORK_SUITES; do [ "$candidate" = "$n" ] && return 0; done
  return 1
}

for suite in "${SHELL_SUITES[@]}"; do
  base="${suite##*/}"   # builtin; see the no-externals note above
  counted=$((counted + 1))
  if [ "$SCOPE" = "hermetic" ] && is_network_suite "$base"; then
    echo "test: [shell] EXCLUDED $suite (network-dependent; TEST_SCOPE=hermetic)"
    row "$suite" "EXCLUDED"
    excluded=$((excluded + 1))
    continue
  fi
  echo "test: [shell] $suite"
  if [ -n "$TIMEOUT_BIN" ]; then
    "$TIMEOUT_BIN" "$SUITE_TIMEOUT" bash "$suite"
  else
    bash "$suite"
  fi
  rc=$?
  if [ "$rc" -eq 124 ] && [ -n "$TIMEOUT_BIN" ]; then
    echo "test: [shell] $suite TIMED OUT after ${SUITE_TIMEOUT}s." >&2
    row "$suite" "TIMED OUT"
    failed=$((failed + 1))
  elif [ "$rc" -ne 0 ]; then
    echo "test: [shell] $suite FAILED (exit $rc)." >&2
    row "$suite" "FAIL"
    failed=$((failed + 1))
  else
    row "$suite" "PASS"
    passed=$((passed + 1))
  fi
done

# ---- the report -------------------------------------------------------------
# Printed with a distinctive header and per-suite rows because a whole-output
# grep is satisfied by the suites' OWN output: an assertion looking for
# "[0-9]+ passed" matches `terraform test`'s summary line even with this entire
# block deleted, which is how a vacuous-assertion class was found in every
# earlier Epic M row.
echo
echo "test: summary"
for r in "${ROWS[@]}"; do echo "$r"; done
echo "  ---"
if [ "$excluded" -ne 0 ]; then
  echo "  $counted suite(s), $passed passed, $failed failed, $excluded excluded"
else
  echo "  $counted suite(s), $passed passed, $failed failed"
fi
if [ "$SCOPE" = "hermetic" ]; then
  echo "  TEST_SCOPE=hermetic: this is NOT the full gate (see EXCLUDED rows)."
fi

# THE `|| [ "$OPA_TEST_RC" -ne 0 ]` IS NOW REDUNDANT, AND IS RECORDED AS AN
# EQUIVALENT MUTANT RATHER THAN DELETED OR CLAIMED AS TESTED. It stopped being
# load-bearing the moment the T8 layer became a COUNTED row above: a failing
# layer now increments `failed`, so the block is entered either way and
# dropping this clause leaves the suite green. It was NOT redundant one commit
# ago — review measured it as one of four surviving mutations then, and the
# fixture that caught it (CASE 13b) still passes for the naming line below.
# Kept as defence in depth: if the counting above is ever removed, this clause
# is what still fails the run. The counting's own removal is caught by
# tests/test_m05_tasks.sh, which owns the exact summary arithmetic.
if [ "$failed" -ne 0 ] || [ "$OPA_TEST_RC" -ne 0 ]; then
  # NAMES WHAT FAILED. With failed=0 and the opa gate red this printed
  # "FAILED — 0 suite(s) did not pass" directly under "13 passed, 0 failed" —
  # the same false-diagnosis class fixed in scripts/lint.sh.
  #
  # THREE CONSTRUCTS HERE WERE RETRO-KILLED BY ONE CHANGE, and only one of the
  # three was recorded — SHAPE TWENTY-TWO. Making the T8 layer a COUNTED row
  # means a failing Rego layer now increments `failed`, so inside this block
  # `failed` can never be 0. That kills, all at once:
  #   1. the outer `|| [ "$OPA_TEST_RC" -ne 0 ]` — recorded above;
  #   2. this inner `if [ "$failed" -ne 0 ]` — MEASURED: removing it leaves
  #      232/0 and 124/0. Dead for the SAME reason, and unrecorded until now;
  #   3. `tests/test_m12_lint_policy.sh`'s absence assertion on the string
  #      "0 suite(s) did not pass" — no mutation of this script can make that
  #      string appear, so the assertion is unfalsifiable. Recorded there.
  # All three are KEPT for the same reason the first is: if the counting is ever
  # removed, each becomes load-bearing again. One change killing three guards is
  # why "grep for it" has to mean grepping for the CAUSE, not the sentence.
  if [ "$failed" -ne 0 ]; then
    echo "test: FAILED — $failed suite(s) did not pass." >&2
  fi
  if [ "$OPA_TEST_RC" -ne 0 ]; then
    echo "test: FAILED — the Rego unit-test layer (opa test policy/) did not pass." >&2
  fi
  exit 1
fi
echo "test: all suites passed."
