#!/usr/bin/env bash
# =============================================================================
# scripts/plan.sh — the `plan` task (M-06, PRD §10 U1).
#
# U1 (PRD.md:248): "`terraform plan` shows the whole plan; `terraform apply`
# requires interactive approval (default)." This task is the SHOW half. It
# never applies, and it must stay that way: U1's coarse gate is only a gate
# while the thing that shows you the change cannot also make it.
#
# WHY `-detailed-exitcode`, and why rc 2 is a SUCCESS here:
#   0 = succeeded, no changes        1 = error        2 = succeeded, changes
# Written the obvious way — `if ! "$IAC" plan ...` — this task would report the
# ORDINARY outcome (changes pending) as a failure, because that outcome is rc 2.
# Written without the flag it has the opposite defect: rc is 0 whether or not
# anything changed, so neither the operator nor M-07 can tell "nothing to do"
# from "about to build a private cluster". The flag is what makes those two
# outcomes distinguishable, and this script reports them differently on purpose.
#
# WHY THE PLAN IS SAVED TO A FILE: O-04 (`scripts/approve.sh`, dep M-06) reads
# `terraform show -json <plan>` to render per-item approval rows, and M-07's
# `up` applies the saved plan so that what was approved is what is applied.
#
# WHY A FAILED PLAN REMOVES THE FILE: the plan file is gitignored and
# invisible, so a stale one is not noticed. The hazard is concrete — plan
# fails, the operator changes nothing, runs `task up`, and applies the
# PREVIOUS plan. The file is therefore removed BEFORE planning and again if the
# plan fails, so its presence always means "this succeeded just now".
#
# WHY `-input=false`: an un-answerable prompt in CI hangs the pipeline until it
# times out. Failing on a missing variable is the better outcome.
#
# THREE preconditions are checked here rather than relayed from terraform,
# whose own messages name neither this repo's tasks nor the path the operator
# actually typed: providers initialised (`.terraform/`), the BACKEND
# initialised (`.terraform/terraform.tfstate`), and the input file present.
# The backend one is listed explicitly because it is the one most likely to
# fire — a fresh clone that has run `task install` has providers and no
# backend — and an earlier version of this sentence said "both", omitting it.
#
# Usage: bash scripts/plan.sh
#        INPUT=inputs/mine.yaml bash scripts/plan.sh
#        PLAN_OUT=/tmp/p.tfplan bash scripts/plan.sh
# =============================================================================
set -uo pipefail

_src_dir="${BASH_SOURCE[0]%/*}"
[ "$_src_dir" = "${BASH_SOURCE[0]}" ] && _src_dir="."
# exit 2 is UNTESTED and near-unreachable (it needs `cd ..` to fail from an
# existing script directory). Kept because an unresolvable project dir is a bug
# in this script rather than a dependency problem, and must not be allowed to
# masquerade as either — but not claimed as covered. Same disposition as
# scripts/validate.sh.
PROJECT_DIR="$(cd "$_src_dir/.." && pwd)" || {
  echo "plan: cannot resolve the project directory from '${BASH_SOURCE[0]}'" >&2
  exit 2
}
cd "$PROJECT_DIR" || exit 2

# Positional arguments were accepted and silently DROPPED. Targeted work is
# M-10/U5's job and now EXISTS as its own tasks, so refusing here and naming
# them is the honest answer (it was "not yet built" until M-10 landed).
#
# REACHABLE THROUGH THE TASK ONLY BECAUSE Taskfile.yml PASSES `{{.CLI_ARGS}}`.
# Without it go-task drops `--` arguments entirely, so `task plan --
# -target=module.network` reached this script with NO arguments and this guard
# could not fire — the refusal was real but unreachable by the route an
# operator actually uses, while a comment here claimed the opposite. The two
# halves have to be checked together, and they are:
# CASE 23 in tests/test_m06_plan.sh drives the task and asserts the refusal.
if [ "$#" -gt 0 ]; then
  echo "plan: FAILED — this task takes no positional arguments, but got: $*" >&2
  echo "  for a targeted plan, use the per-level tasks: task up:<level>" >&2
  echo "  (or task up:incremental) — Tracker M-10/PRD U5." >&2
  echo "  set the input with: INPUT=inputs/your.yaml task plan" >&2
  exit 1
fi

INPUT="${INPUT:-inputs/input.example.yaml}"
# `tfplan` is the default because .gitignore already excludes it (both `tfplan`
# and `*.tfplan`), so the artifact cannot be committed by accident.
PLAN_OUT="${PLAN_OUT:-tfplan}"

# ---- the IaC binary ---------------------------------------------------------
IAC=""
if command -v terraform >/dev/null 2>&1; then IAC="terraform"
elif command -v tofu >/dev/null 2>&1; then IAC="tofu"
else
  echo "plan: FAILED — neither terraform nor tofu is on PATH." >&2
  echo "  install terraform (https://developer.hashicorp.com/terraform/install)" >&2
  echo "  or tofu (https://opentofu.org/docs/intro/install/), then re-run." >&2
  exit 1
fi
echo "plan: using $IAC ($(command -v "$IAC"))"

# ---- preconditions ----------------------------------------------------------
# Guarded on `.terraform/`, deliberately NOT `.terraform.lock.hcl`: that file is
# committed (a hard rule), so it exists on every fresh clone and proves a
# provider PIN, not an INIT — the exact dead check M-01's review found in
# scripts/preflight.sh.
if [ ! -d ".terraform" ]; then
  echo "plan: FAILED — providers are not initialised (no .terraform/), so" >&2
  echo "  '$IAC plan' cannot run." >&2
  echo "  run: task install   (providers from the committed lock)" >&2
  echo "  or:  task init      (providers + the configured backend)" >&2
  exit 1
fi

# THE BACKEND, checked separately from the providers — they are initialised by
# different tasks and `.terraform/` alone does not imply both. `task install`
# runs `init -backend=false` (scripts/install.sh), which creates
# `.terraform/{modules,providers}` and NO `.terraform/terraform.tfstate`. That
# is the ordinary state of a fresh clone that has only been installed, and the
# directory check passed it straight through to terraform, which then said
# "Backend initialization required, please run terraform init ... with the
# -reconfigure or -migrate-state flags" — the relayed wording this script exists
# to pre-empt, and advice that CONTRADICTS this repo, where the backend comes
# from `task init` and -backend-config assembled from input.yaml (C-03/DL-T1).
# Found by running this script on the repo's own shipped tree; the directory
# check was right in principle and too weak for the commonest real case.
if [ ! -f ".terraform/terraform.tfstate" ]; then
  echo "plan: FAILED — the backend is not initialised, so '$IAC plan' cannot" >&2
  echo "  read state. (Providers ARE installed: .terraform/ exists. 'task" >&2
  echo "  install' runs 'init -backend=false' and deliberately stops there.)" >&2
  echo "  run: task init      (backend settings from input.yaml)" >&2
  exit 1
fi

if [ ! -f "$INPUT" ]; then
  echo "plan: FAILED — the input file \"$INPUT\" does not exist." >&2
  echo "  pass another with: INPUT=inputs/your.yaml task plan" >&2
  echo "  or copy the shipped example into inputs/ (see README)." >&2
  exit 1
fi

# ---- remove any stale plan BEFORE planning ----------------------------------
# So the file's presence always means "a plan succeeded just now". Removing it
# only on failure would leave the window where an interrupted run (Ctrl-C, a
# killed shell) keeps the previous plan on disk.
# `drop_plan` VERIFIES rather than assumes. The first version ran `rm -f` and
# then printed "no plan file was left behind" — an unverified claim, and a
# false one the moment `rm` is unavailable or the file is not writable. It was
# caught in test, where a deliberately minimal PATH had no `rm`: the removal
# failed silently and the script asserted the opposite of what was true. A
# stale plan that `task up` can apply is exactly the hazard this exists to
# prevent, so the one thing it must not do is lie about having prevented it.
drop_plan() {
  [ -e "$PLAN_OUT" ] || return 0
  rm -f "$PLAN_OUT" 2>/dev/null
  if [ -e "$PLAN_OUT" ]; then
    echo "plan: FAILED — could not remove the previous plan file ($PLAN_OUT)." >&2
    echo "  it may be stale, and 'task up' would apply THAT plan, not this one." >&2
    echo "  remove it by hand and re-run." >&2
    return 1
  fi
  return 0
}

if [ -e "$PLAN_OUT" ]; then
  echo "plan: removing the previous plan file ($PLAN_OUT) before re-planning"
  drop_plan || exit 1
fi

# ---- the plan ---------------------------------------------------------------
# NOT captured into a variable: the row's Acceptance is "shows plan", and
# buffering it would both delay it and lose the streaming a long plan needs.
echo "plan: $IAC plan -input=false -detailed-exitcode -out=$PLAN_OUT -var input_file=$INPUT"
"$IAC" plan \
  -input=false \
  -detailed-exitcode \
  -out="$PLAN_OUT" \
  -var "input_file=$INPUT"
PLAN_RC=$?

case "$PLAN_RC" in
  0|2)
    # VERIFIED, not assumed — the same discipline as drop_plan, and it was
    # asymmetric until review pointed that out: both arms told the operator
    # "the saved plan is <path>" having never looked. A success rc with no
    # artifact would send `task up` at a file that is not there, or worse at an
    # older one, so it is a failure here even though terraform called it a win.
    if [ ! -f "$PLAN_OUT" ]; then
      echo "plan: FAILED — $IAC exited $PLAN_RC (success) but wrote no plan" >&2
      echo "  file at $PLAN_OUT, so there is nothing for 'task up' to apply." >&2
      exit 1
    fi
    if [ "$PLAN_RC" -eq 0 ]; then
      echo "plan: NO CHANGES — the configuration matches the state."
      echo "  the saved plan is $PLAN_OUT (an empty plan; applying it is a no-op)"
    else
      echo "plan: CHANGES PENDING — review the plan above."
      echo "  the saved plan is $PLAN_OUT"
      echo "  apply exactly this plan with: task up   (U1: apply needs approval)"
    fi
    exit 0
    ;;
  *)
    # Any other code is an error, not just 1. terraform reserves 1, but a
    # signal death surfaces as 130/143 and must not be read as "no changes".
    echo "plan: FAILED — $IAC plan exited $PLAN_RC (see the output above)." >&2
    # Reported from the VERIFIED outcome, not asserted. If the removal fails,
    # drop_plan says so on stderr and the operator learns a stale plan is
    # still there — the opposite of the old unconditional reassurance.
    if drop_plan; then
      echo "  no plan file was left behind, so 'task up' cannot apply a stale plan." >&2
    fi
    exit 1
    ;;
esac
