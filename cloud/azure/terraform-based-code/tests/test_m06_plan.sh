#!/usr/bin/env bash
# =============================================================================
# tests/test_m06_plan.sh — shell test for M-06's `plan` task (scripts/plan.sh).
# Tracker M-06: "`plan` task (`terraform plan`) (U1)", Acceptance "shows plan",
# dep E-02. PRD §10 U1 (PRD.md:248): "`terraform plan` shows the whole plan;
# `terraform apply` requires interactive approval (default)."
#
# THE TRAP THIS SUITE EXISTS FOR: `terraform plan -detailed-exitcode` returns
# **2** when there ARE changes — the ordinary, expected outcome — and a task
# written as `if ! terraform plan ...` therefore reports the normal case as a
# FAILURE. Without `-detailed-exitcode` the opposite problem appears: rc 0
# whether or not anything changed, so no caller can tell "nothing to do" from
# "a cluster is about to be built". Both directions are pinned here.
#
# THE SAFETY PROPERTY: this task writes a plan FILE, because O-04
# (`scripts/approve.sh`, dep M-06) consumes `terraform show -json tfplan` and
# M-07's `up` applies it. A plan file that OUTLIVES a failed plan is therefore
# an apply-the-wrong-thing hazard: the operator sees `plan` fail, fixes
# nothing, runs `up`, and applies the PREVIOUS plan. Pinned by CASE 11.
#
# DISK-CHEAP, carried from M-02 and M-04: no case copies the project. A
# populated `.terraform/` is ~646MB and exhausting the filesystem produced a
# FALSE GREEN once already (terraform failed with "...: write", which satisfied
# assertions while the mechanism never ran). Every case builds a minimal
# scratch tree with stub binaries.
#
# Stub shebangs are absolute `/bin/bash` and stub PATHs hold ONLY the stubs
# plus a symlinked real `rm` — see tests/test_preflight.sh for why the shebangs
# are absolute (`env -i PATH=<stubs> bash` cannot find bash, and
# `#!/usr/bin/env bash` stubs cannot execute; both failures are invisible to
# `command -v` and let assertions pass for the wrong reason). The `rm` is there
# because withholding it made the script's removal fail silently and the suite
# report a FALSE NEGATIVE on the stale-plan hazard: what the harness withholds
# must be something the case under test is actually about.
#
# NO ASSERTION USES A PIPELINE. That is R-34's finding, not a style choice:
# `printf ... | grep -q` under `pipefail` returns **141** when grep exits on the
# first match and printf takes SIGPIPE, so the assertion FAILS while the string
# it is looking for is present. Measured at 0/250 idle, 2.7% ordinary and 19.0%
# under load — an intermittent red that costs hours to chase. The helpers below
# are fork-free instead.
#
# Usage: bash tests/test_m06_plan.sh
# =============================================================================
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLAN="${SELF_DIR}/scripts/plan.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

pass=0
fail=0
skipped=0
check() {
  local desc="$1" result="$2"
  if [ "$result" -eq 0 ]; then echo "PASS: $desc"; pass=$((pass + 1))
  else echo "FAIL: $desc"; fail=$((fail + 1)); fi
}
die() { echo "FATAL: $*" >&2; exit 99; }
# ONE CALL PER ASSERTION THAT DID NOT RUN, so the count is derived from the
# calls rather than typed as a number. It was typed as a number for one round
# and was wrong (3 against an actual 7); the arithmetic caught it, but nothing
# in the suite did. Each call names the assertion it stands in for, so a new
# assertion added to a skippable block without a matching line here is visible
# in the output rather than hidden in a total.
skip_check() { skipped=$((skipped + 1)); echo "SKIP: $1"; }

# ---- fork-free matching (see the R-34 note in the header) --------------------
has() { [[ $1 == *"$2"* ]]; }
has_i() { local h=${1,,} n=${2,,}; [[ $h == *"$n"* ]]; }
file_has() {
  local c=''
  [ -r "$1" ] || die "file_has: cannot read '$1'"
  IFS= read -r -d '' 2>/dev/null c < "$1"
  [[ $c == *"$2"* ]]
}

# ---- a minimal scratch project ----------------------------------------------
# scratch_project <dir> <initialised: yes|providers|no> [input: yes|no]
#
#   yes       — providers AND backend initialised
#   providers — `.terraform/` but NO `.terraform/terraform.tfstate`. This is
#               what `task install` leaves behind (`init -backend=false`), and
#               it is the ordinary state of a fresh clone. The suite had no
#               such fixture, so a guard that only checked the DIRECTORY read
#               as sufficient while the repo's own tree failed through to
#               terraform's "Backend initialization required" — advice that
#               contradicts this repo's `task init`.
#   no        — neither
scratch_project() {
  local d="$1" init="$2" input="${3:-yes}"
  rm -rf "$d"; mkdir -p "$d/scripts" "$d/inputs"
  cp "$PLAN" "$d/scripts/plan.sh"
  printf 'terraform {\n  required_version = ">= 1.7.0"\n}\n' > "$d/versions.tf"
  [ "$input" = "yes" ] && printf 'cluster:\n  name: demo\n' > "$d/inputs/input.example.yaml"
  case "$init" in
    yes)       mkdir -p "$d/.terraform"; : > "$d/.terraform/terraform.tfstate" ;;
    providers) mkdir -p "$d/.terraform" ;;
    no)        : ;;
  esac
  return 0
}

# ---- stubs -------------------------------------------------------------------
# make_stubs <dir> <iac: terraform|tofu|none> <planrc: 0|1|2|1w|130>
#   1w  — WRITES the -out file and THEN fails. terraform can leave a partial
#         artifact behind, and this is the only shape under which the error
#         arm's removal is load-bearing: with an ordinary failure the up-front
#         removal has already cleared the file, so mutating the error arm away
#         changed nothing and read as an equivalent mutant.
#   2nw — reports success (rc 2) but writes NO plan file. terraform should
#         never do this, which is exactly why the script must not TRUST it:
#         `task up` would then be sent at a file that is not there, or at an
#         older one. No fixture produced this shape, so the artifact check was
#         removable with the suite fully green.
#   130 — died on a signal. Neither 0, 1 nor 2, so it proves the catch-all arm
#         rather than the rc==1 branch.
#
# The stub HONOURS `-out=<file>`: it writes the file only when it is about to
# succeed, exactly as terraform does. That is what makes CASE 11 falsifiable —
# a stub that always wrote the file could not distinguish "the script removed
# the stale plan" from "the stub happened to overwrite it".
make_stubs() {
  local d="$1" iac="$2" planrc="$3"
  rm -rf "$d"; mkdir -p "$d"
  # TWO logs. $CALLS is truncated per run, because the per-case assertions
  # ("this run passed -out=", "PREEXISTING_PLAN=no") mean nothing if they can
  # be satisfied by an EARLIER run's line. $ALL_CALLS is never truncated,
  # because the no-apply claim is about every run there has ever been — and
  # while it read the truncated log it covered ONE of the three exit arms.
  # Proven by injection: an `apply` in the no-changes arm and one in the error
  # arm both survived with the suite fully green.
  CALLS="$d/../calls.log"; : > "$CALLS"
  ALL_CALLS="$d/../all_calls.log"; : >> "$ALL_CALLS"

  # A REAL `rm`, symlinked in. The stub PATH is stub-only so each case controls
  # exactly which binaries exist — but `rm` is not a binary under test, it is
  # one every POSIX system has, and withholding it made the script's file
  # removal fail silently. That is a FALSE NEGATIVE: the suite reported the
  # stale-plan hazard as unfixed when the code was right and the environment
  # was wrong. Whatever the harness withholds must be something the case is
  # actually about.
  local rm_real
  rm_real="$(command -v rm)" || die "make_stubs: no rm on PATH to link"
  ln -s "$rm_real" "$d/rm"

  if [ "$iac" != "none" ]; then
    {
      printf '#!/bin/bash\n'
      # `${0##*/}`, not `$(basename "$0")`: the stub PATH deliberately holds
      # only what the case under test should find, so `basename` is not on it
      # and the substitution yielded an EMPTY field. The log line still looked
      # plausible, and the assertion that the plan ran under `tofu` failed
      # while it had. Parameter expansion needs no binary and cannot fork.
      printf 'printf "%%s | %%s | %%s\\n" "$PWD" "${0##*/}" "$*" >> %s\n' "$CALLS"
      printf 'printf "%%s | %%s | %%s\\n" "$PWD" "${0##*/}" "$*" >> %s\n' "$ALL_CALLS"
      printf 'case "$1" in\n'
      printf '  plan)\n'
      printf '    OUT=""\n'
      printf '    for a in "$@"; do case "$a" in -out=*) OUT="${a#-out=}" ;; esac; done\n'
      # Recorded from INSIDE the plan invocation: whether a plan file was still
      # on disk at that moment. Without this the pre-plan removal is invisible
      # to the suite — the error arm removes the file too, so deleting the
      # up-front removal changes no observable outcome and reads as an
      # equivalent mutant when it is really an untested guard.
      printf '    if [ -n "$OUT" ] && [ -e "$OUT" ]; then echo "PREEXISTING_PLAN=yes" >> %s; else echo "PREEXISTING_PLAN=no" >> %s; fi\n' "$CALLS" "$CALLS"
      if [ "$planrc" = "1" ]; then
        printf '    echo "Error: Invalid provider configuration" >&2\n'
        printf '    exit 1 ;;\n'
      elif [ "$planrc" = "1w" ]; then
        printf '    [ -n "$OUT" ] && echo "PARTIAL PLAN" > "$OUT"\n'
        printf '    echo "Error: failed after writing the plan" >&2\n'
        printf '    exit 1 ;;\n'
      elif [ "$planrc" = "2nw" ]; then
        printf '    echo "Terraform will perform the following actions:"\n'
        printf '    exit 2 ;;\n'
      elif [ "$planrc" = "130" ]; then
        printf '    echo "Interrupted." >&2\n'
        printf '    exit 130 ;;\n'
      else
        printf '    echo "Terraform will perform the following actions:"\n'
        printf '    echo "  # module.network.azurerm_virtual_network.this will be created"\n'
        printf '    [ -n "$OUT" ] && echo "STUB PLAN BODY" > "$OUT"\n'
        printf '    exit %s ;;\n' "$planrc"
      fi
      printf '  *) exit 0 ;;\n'
      printf 'esac\n'
    } > "$d/$iac"
    chmod +x "$d/$iac"
  fi
}

run_plan() {  # run_plan <projdir> <stubdir> [env assignments...] -> OUT, RC
  local proj="$1" stub="$2"; shift 2
  OUT="$(cd "$proj" && env -i PATH="$stub" HOME="$WORK" "$@" /bin/bash scripts/plan.sh 2>&1)"
  RC=$?
}

# ---------------------------------------------------------------------------
# R-67 PATTERN WITNESSES. Each string below is asserted ABSENT somewhere in
# this suite and NOTHING here requires the tool under test to emit it, so the
# absence branch would pass just as happily against a traceback, an empty
# file, or a typo in its own pattern. The witness closes the typo route and
# NOTHING ELSE, which is why it is named rather than counted as a positive:
# the pattern is bound ONCE, the absence assertion uses that binding, and the
# SAME binding is proven here still to match a hand-written sample. Misspell
# the pattern and this witness goes red; repoint it and tests/negative_only.py
# reports the orphaned spelling as uncovered.
# ---------------------------------------------------------------------------
P_R67_APPLY=' apply'
SAMPLE_R67_APPLY='< apply>'
P_R67_INPUT_FILE_INPUTS_INPUT_EX='input_file=inputs/input.example.yaml'
SAMPLE_R67_INPUT_FILE_INPUTS_INPUT_EX='<input_file=inputs/input.example.yaml>'
P_R67_NOT_YET_BUILT='not yet built'
SAMPLE_R67_NOT_YET_BUILT='<not yet built>'
P_R67_PLAN='plan'
SAMPLE_R67_PLAN='<plan>'
case "$SAMPLE_R67_APPLY" in *"$P_R67_APPLY"*) check "WITNESS: P_R67_APPLY still matches the string it forbids (SAMPLE_R67_APPLY)" 0;; *) check "WITNESS: P_R67_APPLY still matches the string it forbids (SAMPLE_R67_APPLY)" 1;; esac
case "$SAMPLE_R67_INPUT_FILE_INPUTS_INPUT_EX" in *"$P_R67_INPUT_FILE_INPUTS_INPUT_EX"*) check "WITNESS: P_R67_INPUT_FILE_INPUTS_INPUT_EX still matches the string it forbids (SAMPLE_R67_INPUT_FILE_INPUTS_INPUT_EX)" 0;; *) check "WITNESS: P_R67_INPUT_FILE_INPUTS_INPUT_EX still matches the string it forbids (SAMPLE_R67_INPUT_FILE_INPUTS_INPUT_EX)" 1;; esac
case "$SAMPLE_R67_NOT_YET_BUILT" in *"$P_R67_NOT_YET_BUILT"*) check "WITNESS: P_R67_NOT_YET_BUILT still matches the string it forbids (SAMPLE_R67_NOT_YET_BUILT)" 0;; *) check "WITNESS: P_R67_NOT_YET_BUILT still matches the string it forbids (SAMPLE_R67_NOT_YET_BUILT)" 1;; esac
case "$SAMPLE_R67_PLAN" in *"$P_R67_PLAN"*) check "WITNESS: P_R67_PLAN still matches the string it forbids (SAMPLE_R67_PLAN)" 0;; *) check "WITNESS: P_R67_PLAN still matches the string it forbids (SAMPLE_R67_PLAN)" 1;; esac


# =============================================================================
# CASES: 1-23 — the case set this file declares. check_refs.py asserts that the
# banners it finds EQUAL this set, so a `# CASE n —` the author did not intend —
# inside a heredoc, a jq or awk program, any generated content — is a LOUD
# mismatch rather than a silently-minted extra definition. Scoped honestly:
# that holds for files the checker SCANS (tests/*.sh, scripts/*.sh) and for
# declarations, which are honoured only for files on its DECLARING_SUITES
# allowlist. A suite moved outside those globs is simply unscanned.
# Update it when you add or remove a case; that is the point of declaring it.

# CASE 1 — changes pending (terraform rc 2) is SUCCESS, not failure
# =============================================================================
P="$WORK/p1"; scratch_project "$P" yes
make_stubs "$WORK/bin1" terraform 2
run_plan "$P" "$WORK/bin1"
check "rc 2 (changes pending) => the task SUCCEEDS" \
  "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"

# CASE 2 — and it says CHANGES are pending, so the operator knows which it got
# =============================================================================
has_i "$OUT" "changes" && check "a pending-changes run says so" 0 \
                       || check "a pending-changes run says so" 1

# CASE 3 — the plan body is SHOWN. This is the row's whole Acceptance
# ("shows plan"), and a task that captured terraform's output and printed only
# a verdict would satisfy every other case here while failing this one.
# =============================================================================
has "$OUT" "Terraform will perform the following actions:" \
  && check "the plan body reaches the operator (Acceptance: shows plan)" 0 \
  || check "the plan body reaches the operator (Acceptance: shows plan)" 1
has "$OUT" "azurerm_virtual_network.this will be created" \
  && check "the per-resource plan lines reach the operator" 0 \
  || check "the per-resource plan lines reach the operator" 1

# CASE 4 — no changes (terraform rc 0) also succeeds, and is REPORTED
# DIFFERENTLY from rc 2. Without -detailed-exitcode both collapse to rc 0 and
# no caller can tell "nothing to do" from "about to build a cluster".
# =============================================================================
P="$WORK/p4"; scratch_project "$P" yes
make_stubs "$WORK/bin4" terraform 0
run_plan "$P" "$WORK/bin4"
check "rc 0 (no changes) => the task SUCCEEDS" \
  "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
NOCHANGE_OUT="$OUT"
has_i "$OUT" "no changes" && check "a no-changes run says NO changes" 0 \
                          || check "a no-changes run says NO changes" 1

# CASE 5 — the two outcomes are DISTINGUISHABLE. Asserted as a difference
# rather than by two greps: a script that printed the same summary for both
# would pass CASE 2 and CASE 4 individually and still be useless to M-07.
# =============================================================================
P="$WORK/p5"; scratch_project "$P" yes
make_stubs "$WORK/bin5" terraform 2
run_plan "$P" "$WORK/bin5"
[ "$OUT" != "$NOCHANGE_OUT" ] \
  && check "the no-changes and changes-pending reports DIFFER" 0 \
  || check "the no-changes and changes-pending reports DIFFER" 1
# The DIRECTION, not just the difference. Folding rc 2 into the rc-0 arm left
# "they differ" green while the task told the operator "NO CHANGES" with a
# whole cluster pending — a misreport far worse than a wrong exit code. Both
# halves are asserted because either alone is satisfiable by the wrong verdict.
has "$OUT" "CHANGES PENDING" \
  && check "rc 2 is reported as CHANGES PENDING" 0 \
  || check "rc 2 is reported as CHANGES PENDING" 1
has "$OUT" "NO CHANGES" \
  && check "rc 2 is NOT reported as NO CHANGES" 1 \
  || check "rc 2 is NOT reported as NO CHANGES" 0
has "$NOCHANGE_OUT" "NO CHANGES" \
  && check "rc 0 is reported as NO CHANGES" 0 \
  || check "rc 0 is reported as NO CHANGES" 1

# CASE 6 — -detailed-exitcode is actually passed. CASES 1-5 are the behaviour;
# this is the mechanism, and it is asserted separately because a script could
# fake the distinction by grepping terraform's prose instead.
# =============================================================================
CALLS_5="$WORK/calls.log"
file_has "$CALLS_5" "-detailed-exitcode" \
  && check "plan is invoked with -detailed-exitcode" 0 \
  || check "plan is invoked with -detailed-exitcode" 1

# CASE 7 — -input=false, so a missing variable fails in CI instead of blocking
# forever on a prompt no one can answer.
# =============================================================================
file_has "$CALLS_5" "-input=false" \
  && check "plan is invoked with -input=false (CI cannot hang on a prompt)" 0 \
  || check "plan is invoked with -input=false (CI cannot hang on a prompt)" 1

# CASE 8 — the plan is SAVED, and to the path O-04/M-07 expect. Both the flag
# and the resulting file are asserted: the flag alone would pass even if
# terraform were invoked in a directory where the write silently went elsewhere.
# =============================================================================
file_has "$CALLS_5" "-out=" \
  && check "plan is invoked with -out= (O-04 and M-07 consume the file)" 0 \
  || check "plan is invoked with -out= (O-04 and M-07 consume the file)" 1
[ -f "$WORK/p5/tfplan" ] \
  && check "the saved plan file exists after a successful plan" 0 \
  || check "the saved plan file exists after a successful plan" 1

# CASE 9 — the operator is TOLD the file exists and what consumes it. A plan
# file written silently is a trap: it is gitignored, so the only way to learn
# it is there is to be told.
# =============================================================================
# The REPORT names it, not the command echo. `has "$OUT" "tfplan"` was
# satisfied by the `plan: terraform plan ... -out=tfplan` line the script prints
# BEFORE planning, so deleting the summary line left this green.
has "$OUT" "the saved plan is tfplan" \
  && check "the report names the plan file it wrote" 0 \
  || check "the report names the plan file it wrote" 1

# CASE 10 — the input file is passed through as -var, honouring INPUT. Without
# this the task plans the DEFAULT input while the operator believes it planned
# theirs — a wrong plan that looks right.
# =============================================================================
P="$WORK/p10"; scratch_project "$P" yes
printf 'cluster:\n  name: other\n' > "$P/inputs/other.yaml"
make_stubs "$WORK/bin10" terraform 2
run_plan "$P" "$WORK/bin10" INPUT="inputs/other.yaml"
file_has "$WORK/calls.log" "input_file=inputs/other.yaml" \
  && check "INPUT reaches terraform as -var input_file=<path>" 0 \
  || check "INPUT reaches terraform as -var input_file=<path>" 1

# CASE 11 — A FAILED PLAN LEAVES NO PLAN FILE, even when a stale one was there.
# The hazard: plan fails, the operator changes nothing, runs `task up`, and
# applies the PREVIOUS plan. The stub writes -out only on success, so this
# genuinely tests the script's removal rather than the stub's overwrite.
# =============================================================================
P="$WORK/p11"; scratch_project "$P" yes
echo "STALE PLAN FROM AN EARLIER RUN" > "$P/tfplan"
make_stubs "$WORK/bin11" terraform 1
run_plan "$P" "$WORK/bin11"
# BOUND, not read later from $OUT. The cases below this point run their own
# `run_plan`, which overwrites $OUT — and when one was inserted between this
# case and CASE 12, CASE 12 silently began asserting against the WRONG run's
# output and failed. An assertion that depends on no other case having been
# added above it is an assertion waiting to break.
ERR_OUT="$OUT"
check "a terraform error => the task FAILS" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
[ ! -f "$P/tfplan" ] \
  && check "a FAILED plan leaves no plan file (cannot apply a stale plan)" 0 \
  || check "a FAILED plan leaves no plan file (cannot apply a stale plan)" 1
# The stale plan is gone BEFORE terraform runs, not merely cleaned up after.
# Deleting the up-front removal leaves every other assertion here green,
# because the error arm removes the file too.
file_has "$WORK/calls.log" "PREEXISTING_PLAN=no" \
  && check "the stale plan is removed BEFORE terraform is invoked" 0 \
  || check "the stale plan is removed BEFORE terraform is invoked" 1
has "$OUT" "removing the previous plan file" \
  && check "the up-front removal is announced" 0 \
  || check "the up-front removal is announced" 1

# ...and when the removal CANNOT happen, the task says so instead of claiming
# the file is gone. This branch exists because the first implementation printed
# "no plan file was left behind" unconditionally — a claim it had not checked,
# and false exactly when it mattered. Made unremovable by taking write
# permission off the directory, then restored immediately.
P_RO="$WORK/p11ro"; scratch_project "$P_RO" yes
echo "STALE PLAN" > "$P_RO/tfplan"
# rc 2, NOT rc 1: with a failing plan the error arm reports the problem anyway,
# so `drop_plan || exit 1` could be mutated to `|| true` with nothing failing.
# Under rc 2 the difference is stark — continuing past an unremovable stale
# plan makes the script announce CHANGES PENDING while the file on disk is the
# OLD plan, which is precisely the thing `task up` would then apply.
make_stubs "$WORK/bin11ro" terraform 2
chmod 555 "$P_RO"
run_plan "$P_RO" "$WORK/bin11ro"
chmod 755 "$P_RO"
if [ -f "$P_RO/tfplan" ]; then
  has_i "$OUT" "could not remove" \
    && check "an unremovable stale plan is REPORTED, not claimed removed" 0 \
    || check "an unremovable stale plan is REPORTED, not claimed removed" 1
  check "an unremovable stale plan FAILS the task" \
    "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
  has "$OUT" "CHANGES PENDING" \
    && check "it does NOT report success over an unremovable stale plan" 1 \
    || check "it does NOT report success over an unremovable stale plan" 0
else
  # Running as a user who can delete regardless (root) makes this case
  # unfalsifiable; say so rather than scoring a pass it did not earn.
  skip_check "an unremovable stale plan is REPORTED (this user can delete it)"
  skip_check "an unremovable stale plan FAILS the task (this user can delete it)"
  skip_check "no success reported over an unremovable stale plan (this user can delete it)"
fi

# CASE 12 — and terraform's own error text is surfaced, not swallowed behind a
# generic message.
# =============================================================================
has "$ERR_OUT" "Invalid provider configuration" \
  && check "terraform's own error reaches the operator" 0 \
  || check "terraform's own error reaches the operator" 1

# CASE 13 — an uninitialised tree fails FAST, names the remedy, and does NOT
# invoke terraform. `terraform plan` would otherwise emit its own
# "Please run terraform init", which names neither this repo's task nor the
# lock that governs the install.
# =============================================================================
P="$WORK/p13"; scratch_project "$P" no
make_stubs "$WORK/bin13" terraform 2
run_plan "$P" "$WORK/bin13"
check "an uninitialised tree fails" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "task install" && check "it names 'task install' as the remedy" 0 \
                          || check "it names 'task install' as the remedy" 1
file_has "$WORK/calls.log" "$P_R67_PLAN" \
  && check "it does NOT invoke terraform plan" 1 \
  || check "it does NOT invoke terraform plan" 0

# CASE 14 — a missing input file fails BEFORE terraform runs, naming the file.
# terraform's own failure for this is a variable-validation error that names
# the variable, not the task or the path the operator actually typed.
# =============================================================================
P="$WORK/p14"; scratch_project "$P" yes no
make_stubs "$WORK/bin14" terraform 2
run_plan "$P" "$WORK/bin14"
check "a missing input file fails" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "inputs/input.example.yaml" \
  && check "the missing-input failure names the file" 0 \
  || check "the missing-input failure names the file" 1

# CASE 15 — no IaC binary at all fails with install guidance; and `tofu` is
# accepted in terraform's absence (the OpenTofu-compatibility hard rule).
# `apply` is never invoked by this task under ANY of the above — U1 makes plan
# a gate, and a plan task that could apply would defeat it.
# =============================================================================
P="$WORK/p15"; scratch_project "$P" yes
make_stubs "$WORK/bin15" none 2
run_plan "$P" "$WORK/bin15"
check "no terraform and no tofu => the task fails" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has_i "$OUT" "tofu" \
  && check "the no-binary failure mentions tofu as an alternative" 0 \
  || check "the no-binary failure mentions tofu as an alternative" 1

P="$WORK/p15b"; scratch_project "$P" yes
make_stubs "$WORK/bin15b" tofu 2
run_plan "$P" "$WORK/bin15b"
check "tofu alone is sufficient (OpenTofu compatibility)" \
  "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
file_has "$WORK/calls.log" "| tofu | plan" \
  && check "the plan actually ran under tofu" 0 \
  || check "the plan actually ran under tofu" 1


# CASE 16 — terraform WRITES a plan and then fails. The up-front removal cannot
# help here (the file is created after it), so this is the only shape that
# makes the error arm's removal load-bearing — without it the operator is left
# with a PARTIAL plan that `task up` would happily apply.
# =============================================================================
P="$WORK/p16"; scratch_project "$P" yes
make_stubs "$WORK/bin16" terraform 1w
run_plan "$P" "$WORK/bin16"
check "a plan that fails AFTER writing the file => the task FAILS" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
[ ! -f "$P/tfplan" ] \
  && check "the partially-written plan is removed on failure" 0 \
  || check "the partially-written plan is removed on failure" 1

# CASE 17 — a plan killed by a signal (rc 130) is neither 0, 1 nor 2. Handled
# by the catch-all arm; narrowing that arm to rc 1 made an interrupted plan
# report SUCCESS and keep its file, which is the stale-plan hazard arriving by
# the one route the other cases do not cover.
# =============================================================================
P="$WORK/p17"; scratch_project "$P" yes
echo "STALE" > "$P/tfplan"
make_stubs "$WORK/bin17" terraform 130
run_plan "$P" "$WORK/bin17"
check "a signal-killed plan (rc 130) => the task FAILS" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "exited 130" \
  && check "the failure names the actual exit code" 0 \
  || check "the failure names the actual exit code" 1
[ ! -f "$P/tfplan" ] \
  && check "a signal-killed plan leaves no plan file" 0 \
  || check "a signal-killed plan leaves no plan file" 1

# CASE 18 — the TASK, not just the script: `task plan INPUT=<path>` must reach
# terraform. go-task CLI arguments set template VARIABLES, not environment
# variables, so a task body of bare `bash scripts/plan.sh` ignored the override
# and planned the DEFAULT input — a wrong plan that looks right, and then what
# `task up` applies. Every case above drove the script directly, which is
# exactly why this went unnoticed.
# =============================================================================
TASK_BIN="$(command -v task 2>/dev/null)"
if [ -z "$TASK_BIN" ]; then
  # COUNTED, not just announced. Without go-task the CASE-18 block vanishes and
  # the suite printed "54 passed, 0 failed" with scripts/test.sh reporting PASS
  # — so the fix for the highest-severity finding of the previous round would
  # disappear silently on any machine lacking a PRD §13 tool. Sibling
  # tests/test_validate.sh already reports a skipped count; this one did not.
  skip_check "task plan INPUT=<path> succeeds (go-task not on PATH)"
  skip_check "task plan INPUT=<path> reaches terraform (go-task not on PATH)"
  skip_check "task plan did NOT fall back to the default (go-task not on PATH)"
  skip_check "task plan PLAN_OUT=<alt> succeeds (go-task not on PATH)"
  skip_check "task plan PLAN_OUT=<alt> reaches terraform (go-task not on PATH)"
else
  P="$WORK/p18"; scratch_project "$P" yes
  printf 'cluster:\n  name: viataskfile\n' > "$P/inputs/other.yaml"
  cp "$SELF_DIR/Taskfile.yml" "$P/Taskfile.yml"
  make_stubs "$WORK/bin18" terraform 2
  ln -sf "$TASK_BIN" "$WORK/bin18/task"
  ln -sf /bin/bash "$WORK/bin18/bash"
  OUT="$(cd "$P" && env -i PATH="$WORK/bin18" HOME="$WORK" \
        "$TASK_BIN" plan INPUT=inputs/other.yaml 2>&1)"
  RC=$?
  check "task plan INPUT=<path> succeeds" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
  file_has "$WORK/calls.log" "input_file=inputs/other.yaml" \
    && check "task plan INPUT=<path> reaches terraform (not the default)" 0 \
    || check "task plan INPUT=<path> reaches terraform (not the default)" 1
  file_has "$WORK/calls.log" "$P_R67_INPUT_FILE_INPUTS_INPUT_EX" \
    && check "task plan did NOT fall back to the default input" 1 \
    || check "task plan did NOT fall back to the default input" 0

  # PLAN_OUT through the Taskfile as well. CASE 20 proves the SCRIPT honours
  # it; this proves the task passes it, which is a separate mechanism and was
  # separately removable.
  P="$WORK/p18b"; scratch_project "$P" yes
  cp "$SELF_DIR/Taskfile.yml" "$P/Taskfile.yml"
  make_stubs "$WORK/bin18b" terraform 2
  ln -sf "$TASK_BIN" "$WORK/bin18b/task"
  ln -sf /bin/bash "$WORK/bin18b/bash"
  OUT="$(cd "$P" && env -i PATH="$WORK/bin18b" HOME="$WORK" \
        "$TASK_BIN" plan PLAN_OUT=viatask.tfplan 2>&1)"
  RC=$?
  check "task plan PLAN_OUT=<alt> succeeds" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
  file_has "$WORK/calls.log" "-out=viatask.tfplan" \
    && check "task plan PLAN_OUT=<alt> reaches terraform" 0 \
    || check "task plan PLAN_OUT=<alt> reaches terraform" 1
fi

# CASE 19 — providers installed but the BACKEND not initialised. `task install`
# runs `init -backend=false`, so this is the ordinary state of a fresh clone,
# and it is the state the repo itself was in when this was found.
# =============================================================================
P="$WORK/p19"; scratch_project "$P" providers
make_stubs "$WORK/bin19" terraform 2
run_plan "$P" "$WORK/bin19"
check "an install-only tree (no backend) fails" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "task init" \
  && check "the backend failure names 'task init' as the remedy" 0 \
  || check "the backend failure names 'task init' as the remedy" 1
file_has "$WORK/calls.log" "$P_R67_PLAN" \
  && check "an install-only tree does NOT reach terraform plan" 1 \
  || check "an install-only tree does NOT reach terraform plan" 0

# CASE 20 — PLAN_OUT is a documented override and was covered by nothing:
# hardcoding the default left the suite fully green.
# =============================================================================
P="$WORK/p20"; scratch_project "$P" yes
make_stubs "$WORK/bin20" terraform 2
run_plan "$P" "$WORK/bin20" PLAN_OUT="custom.tfplan"
check "PLAN_OUT=<alt> succeeds" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
file_has "$WORK/calls.log" "-out=custom.tfplan" \
  && check "PLAN_OUT reaches terraform as -out=<alt>" 0 \
  || check "PLAN_OUT reaches terraform as -out=<alt>" 1
[ -f "$P/custom.tfplan" ] \
  && check "the plan is written at PLAN_OUT, not the default" 0 \
  || check "the plan is written at PLAN_OUT, not the default" 1
[ ! -f "$P/tfplan" ] \
  && check "the default path is NOT also written" 0 \
  || check "the default path is NOT also written" 1

# CASE 21 — terraform reports SUCCESS but writes no plan file. The script must
# not relay a success it cannot substantiate: `task up` would be pointed at a
# file that does not exist, or at an older one that does.
# =============================================================================
P="$WORK/p21"; scratch_project "$P" yes
make_stubs "$WORK/bin21" terraform 2nw
run_plan "$P" "$WORK/bin21"
check "success with no plan file written => the task FAILS" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "wrote no plan" \
  && check "the failure says the plan file is missing" 0 \
  || check "the failure says the plan file is missing" 1
has "$OUT" "CHANGES PENDING" \
  && check "it does NOT report CHANGES PENDING with no artifact" 1 \
  || check "it does NOT report CHANGES PENDING with no artifact" 0

# CASE 22 — positional arguments are REFUSED rather than silently dropped.
# `task plan -- -target=module.network` did nothing and said nothing; targeted
# plans are M-10/U5, which now exists, so the refusal points at it.
# =============================================================================
P="$WORK/p22"; scratch_project "$P" yes
make_stubs "$WORK/bin22" terraform 2
OUT="$(cd "$P" && env -i PATH="$WORK/bin22" HOME="$WORK" \
      /bin/bash scripts/plan.sh -target=module.network 2>&1)"
RC=$?
check "a positional argument is refused" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "-target=module.network" \
  && check "the refusal echoes back what was passed" 0 \
  || check "the refusal echoes back what was passed" 1
has "$OUT" "M-10" \
  && check "the refusal names the row that owns targeting" 0 \
  || check "the refusal names the row that owns targeting" 1
# AND IT POINTS AT THE TASKS THAT NOW EXIST. Until M-10 landed this message
# said targeted plans were "not yet built"; M-10 made that false and reworded
# it. Nothing pinned the wording — both the old and the new text contain
# "M-10", so reverting all four scripts to the false version left this suite
# and test_m09_tasks green. Asserted here because a refusal that names a
# non-existent capability is worse than no guidance at all.
has "$OUT" "task up:" \
  && check "and points at the up:<level> tasks, which now exist" 0 \
  || check "and points at the up:<level> tasks, which now exist" 1
has "$OUT" "$P_R67_NOT_YET_BUILT" \
  && check "and does NOT still say targeting is unbuilt" 1 \
  || check "and does NOT still say targeting is unbuilt" 0
file_has "$WORK/calls.log" "$P_R67_PLAN" \
  && check "a refused invocation does NOT reach terraform" 1 \
  || check "a refused invocation does NOT reach terraform" 0

# CASE 23 — the positional-argument refusal, reached THROUGH the task. CASE 22
# proves the script refuses; this proves an operator can actually get there.
# `task plan -- -target=x` dropped the argument before it reached the script, so
# the guard was real in the script and unreachable by the only route anyone
# uses. Both halves have to be asserted, because either alone looks complete.
# =============================================================================
if [ -z "$TASK_BIN" ]; then
  skip_check "task plan -- -target=x is REFUSED (go-task not on PATH)"
  skip_check "the task-level refusal is the POSITIONAL-ARG guard (go-task not on PATH)"
  skip_check "a refused task invocation does NOT reach terraform (go-task not on PATH)"
else
  P="$WORK/p23"; scratch_project "$P" yes
  cp "$SELF_DIR/Taskfile.yml" "$P/Taskfile.yml"
  make_stubs "$WORK/bin23" terraform 2
  ln -sf "$TASK_BIN" "$WORK/bin23/task"
  ln -sf /bin/bash "$WORK/bin23/bash"
  OUT="$(cd "$P" && env -i PATH="$WORK/bin23" HOME="$WORK" \
        "$TASK_BIN" plan -- -target=module.network 2>&1)"
  RC=$?
  check "task plan -- -target=x is REFUSED (not silently dropped)" \
    "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
  # The REFUSAL specifically, not merely a non-zero exit: any unrelated
  # task-level failure (a Taskfile typo, a missing binary) satisfies rc != 0
  # plus "terraform not reached", so those two alone would let this case pass
  # while proving nothing about the guard.
  has "$OUT" "takes no positional arguments" \
    && check "the task-level refusal is the POSITIONAL-ARG guard" 0 \
    || check "the task-level refusal is the POSITIONAL-ARG guard" 1
  file_has "$WORK/calls.log" "$P_R67_PLAN" \
    && check "a refused task invocation does NOT reach terraform" 1 \
    || check "a refused task invocation does NOT reach terraform" 0
fi

# ---- U1's no-apply invariant, over EVERY run in this file --------------------
# PLACED LAST, and that position is the whole point. This block previously sat
# mid-file, so the seven runs below it — CASES 16-22, every case added by the
# last review round — were outside the invariant it claims to prove. Measured:
# an `apply` injected into the artifact-missing branch (reached only by CASE 21)
# and one injected into the signal arm (CASE 17) BOTH survived with the suite
# fully green. The comment then said "EVERY run in this file ... and the signal
# arm", which was false on both counts: an enumerative claim that named the very
# arm it could not see. An assertion about all runs has to run after all of them.
EVERY_CALL=''
[ -r "$WORK/all_calls.log" ] && IFS= read -r -d '' 2>/dev/null EVERY_CALL < "$WORK/all_calls.log"
[ -n "$EVERY_CALL" ] || die "the accumulated call log is empty — nothing was verified"
has "$EVERY_CALL" "$P_R67_APPLY" \
  && check "the plan task NEVER invokes apply, in ANY arm (U1 keeps plan a gate)" 1 \
  || check "the plan task NEVER invokes apply, in ANY arm (U1 keeps plan a gate)" 0
# Not vacuous: the log must actually hold plan invocations, and must hold the
# arms the claim above depends on. Derived from the log rather than asserted.
has "$EVERY_CALL" "-detailed-exitcode" \
  && check "the accumulated log really holds plan invocations" 0 \
  || check "the accumulated log really holds plan invocations" 1
# THE LAST logged invocation, so "every run" is shown to reach the end. Each
# log line is `$PWD | <binary> | <args>`, so the project directory makes every
# case distinguishable — `/p21 |` is CASE 21, the final case that reaches
# terraform (CASE 22 and CASE 23 are refused before it and log nothing).
#
# Two earlier attempts at this witness were wrong, both in the same direction —
# claiming reach the probe did not have. `PREEXISTING_PLAN=no` is written only
# to the PER-RUN log and comes from CASE 11, an EARLY case. Then
# `-out=custom.tfplan` (CASE 20) was chosen on the false premise that CASE 21
# was "indistinguishable from earlier cases"; it is not, and settling for an
# earlier witness on a wrong premise is how a probe ends up proving less than
# its comment says.
has "$EVERY_CALL" "/p21 |" \
  && check "the accumulated log reaches the LAST logging case (CASE 21)" 0 \
  || check "the accumulated log reaches the LAST logging case (CASE 21)" 1

# =============================================================================
echo
echo "test_m06_plan: $pass passed, $fail failed, $skipped skipped"
[ "$skipped" -eq 0 ] || echo "  NOTE: skipped assertions are NOT evidence — see the SKIP lines above."
[ "$fail" -eq 0 ] || exit 1
