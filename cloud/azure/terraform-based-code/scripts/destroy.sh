#!/usr/bin/env bash
# =============================================================================
# scripts/destroy.sh — the `destroy` task (M-09, PRD §13).
#
# Teardown of the WHOLE state (PRD §13). This is the most destructive command in
# the repo, so it owns none of its own safety: the plan it builds is a destroy
# plan, and every gate that decides whether to apply it is U8's, in up.sh.
#
# `decommission` — applying only the `lifecycle.delete:true` set — is a DIFFERENT
# task (PRD §13, Tracker O-06) and is deliberately not this one.
#
# IT DOES NOT RE-IMPLEMENT THE U8 GATE. It builds a plan in destroy mode and
# hands it to `scripts/up.sh` (M-07), which carries the gate that a long series
# of review rounds hardened, each closing one more route to an ungated apply.
# NO ROUTE COUNT IS GIVEN, and the reason is a small cautionary tale. The
# records give TWELVE review rounds (tracker-status.md's M-07 row, and commit
# db3f6b3) and disagree on how many ROUTES were closed — that row enumerates
# seven, plus one over-correction, which is the opposite of a bypass, while the
# commit says eight. A FIFTH attempt is recorded here because it failed in a
# new way: this paragraph cited `up.sh` BY LINE NUMBER for a scope decision
# made "after nine review rounds", and M-10 then retired that figure from the
# note it quoted — so the sentence went on attributing a number to a file that
# no longer stated one, and the number it pointed at had meanwhile become an
# unrelated error-message line. R-49 repaired it by naming the target: the
# "SCOPE DECISION, MADE ONCE FOR THE WHOLE FAMILY" note in `scripts/up.sh`,
# which now gives no count either, for these same reasons. Earlier versions
# mis-cited that note as up.sh's header and as a rival count of routes, and the
# version before those wrote "twelve review rounds, each closing a distinct
# route" — quietly RAISING the claim to twelve while appearing to drop it.
# Five attempts, five different errors, which is the argument for naming no
# number at all. The enumeration lives in tracker-status.md's M-07 row. A second
# copy of that logic here would be the most dangerous thing this item could
# contain — so the plan is built, and the decision about whether to apply it
# stays in exactly one place.
#
# ITS OWN PLAN FILE, and that is a safety property rather than tidiness.
# `scripts/up.sh` applies whatever `PLAN_OUT` names, defaulting to `tfplan`.
# Writing here would mean an interrupted run left a destroy plan at the path
# the next `task up` applies. `destroy.tfplan` is covered by .gitignore's `*.tfplan`,
# and a pending `tfplan` is left untouched.
#
# Usage: bash scripts/destroy.sh
# =============================================================================
set -uo pipefail

if [ "$#" -gt 0 ]; then
  echo "destroy: FAILED — this task takes no positional arguments, but got: $*" >&2
  echo "  targeted work is the per-level tasks: task up:<level> (M-10/U5)." >&2
  exit 1
fi

_src_dir="${BASH_SOURCE[0]%/*}"
[ "$_src_dir" = "${BASH_SOURCE[0]}" ] && _src_dir="."
PROJECT_DIR="$(cd "$_src_dir/.." && pwd)" || {
  echo "destroy: cannot resolve the project directory from '${BASH_SOURCE[0]}'" >&2
  exit 2
}
cd "$PROJECT_DIR" || exit 2

INPUT="${INPUT:-inputs/input.example.yaml}"
PLAN_OUT="destroy.tfplan"

# ---- the IaC binary ---------------------------------------------------------
IAC=""
if command -v terraform >/dev/null 2>&1; then IAC="terraform"
elif command -v tofu >/dev/null 2>&1; then IAC="tofu"
else
  echo "destroy: FAILED — neither terraform nor tofu is on PATH." >&2
  echo "  install terraform (https://developer.hashicorp.com/terraform/install)" >&2
  echo "  or tofu (https://opentofu.org/docs/intro/install/), then re-run." >&2
  exit 1
fi
echo "destroy: using $IAC ($(command -v "$IAC"))"

# ---- preconditions ----------------------------------------------------------
# Providers and the backend are initialised by DIFFERENT tasks, so `.terraform/`
# alone does not imply both: `task install` runs `init -backend=false` and
# leaves no `.terraform/terraform.tfstate`.
#
# WHY THIS GUARD'S `exit 1` IS ASSERTED BY A MESSAGE AND NOT BY AN OUTCOME.
# Deleting that exit does not change the outcome at all: no `.terraform/`
# implies no `.terraform/terraform.tfstate`, so the backend guard below is
# always reached, always fires, and the run still exits 1 without planning.
# Every outcome-shaped assertion therefore stays green, and this mutation
# survived a 52-mutation battery.
#
# It was then recorded HERE as an unassertable redundancy — wrongly, and the
# wording is worth remembering: it claimed no assertion "can" falsify the exit
# without pinning an accident of ordering. Review round 13 falsified that in
# one line. The guard's value is that it names the RIGHT remedy first
# (`task install`, not `task init`), and "the providers failure does NOT also
# name 'task init'" asserts exactly that property — it is now the sole detector
# of this exit. The lesson is the one R-30 states: a surviving mutation is a
# question, and "equivalent mutant" is the answer that needs the most evidence,
# not the least. It was not unassertable; it was unasserted.
if [ ! -d ".terraform" ]; then
  echo "destroy: FAILED — providers are not initialised (no .terraform/)." >&2
  echo "  run: task install   (providers from the committed lock)" >&2
  exit 1
fi
if [ ! -f ".terraform/terraform.tfstate" ]; then
  echo "destroy: FAILED — the backend is not initialised, so state cannot be read." >&2
  echo "  run: task init      (backend settings from input.yaml)" >&2
  exit 1
fi
if [ ! -f "$INPUT" ]; then
  echo "destroy: FAILED — the input file \"$INPUT\" does not exist." >&2
  echo "  pass another with: INPUT=inputs/your.yaml task destroy" >&2
  exit 1
fi
# The DELEGATION's single point of failure, checked before anything is planned:
# without up.sh there is no gate, and this task must never fall back to applying
# on its own.
if [ ! -f "scripts/up.sh" ]; then
  echo "destroy: FAILED — scripts/up.sh is missing, and this task deliberately" >&2
  echo "  does not apply on its own: up.sh is where the U8 destroy gate lives." >&2
  echo "  It is Tracker M-07's deliverable. Restore it before re-running." >&2
  exit 1
fi

# ---- plan -------------------------------------------------------------------
# `-detailed-exitcode`, so 0 (nothing to do) and 2 (something to do) are both
# SUCCESS and anything else is a real failure — the same convention M-06's
# `plan` task uses, and the reason it can tell those two apart at all.
# ARMED BEFORE THE PLAN RUNS, which is the whole point. An earlier version
# armed it AFTER the plan returned — so during the plan, exactly when the file
# appears and an interrupt is most likely, nothing was armed. The test caught
# that: signalling a run blocked in `plan` left `destroy.tfplan` on disk, and
# `task up PLAN_OUT=destroy.tfplan` applies it verbatim.
#
# Ctrl-C at a terminal signals the whole foreground GROUP, so terraform dies
# and this shell then runs the trap. (bash defers a trap until the current
# foreground command finishes, which is why signalling the shell alone is not
# enough — a detail the test models by running the job under JOB CONTROL
# (`set -m`) and signalling the whole process group, which is what a
# terminal does. NOT with `setsid`: the one fixture that used it was
# deleted in round 9 precisely because orphaning the child made the exit
# status unassertable, so it could not tell a delivered signal from none.)
# SPLIT, so the exit code says WHICH signal arrived: 128+signo is the
# convention every CI runner already decodes, and M-11 is the first consumer.
# Both arms are driven by the sweep in tests/test_m09_tasks.sh, under job
# control (`set -m`) so SIGINT is actually deliverable.
#
# MEASURED, after getting it wrong once: on Ctrl-C during the plan, THIS TRAP
# FIRES. Mutating its body to `exit 99` makes the run exit 99, and mutating
# the plan-failure arm below to `exit 88` still yields 130 — so the trap is
# the Ctrl-C path and that arm is never reached by it.
#
# BOTH ARMS ARE LOAD-BEARING, and the INT arm needed a second fixture to prove
# it. This is worth recording as a method failure, not just a result. Deleting
# the INT trap outright survived the whole battery as it stood BEFORE the
# up.sh-window fixture below existed, while WEAKENING it
# (keeping the plan, exiting 0) was caught — and I very nearly wrote that up as
# an equivalent mutant on the reasoning that the plan-failure arm below removes
# the file anyway. That reasoning was sound ONLY for the window the fixtures
# happened to cover: every interrupt fixture signalled during the PLAN, where
# the signal reaches the plan child and that arm does the cleanup.
#
# The reachable case is outside that window, and it is the LIKELIEST Ctrl-C in
# real operation rather than an exotic one: scripts/up.sh has no trap of its
# own, and with humanInteraction:true it BLOCKS on a human re-typing the
# destroy address. Interrupting there with this trap deleted leaves the plan on
# disk — the exact hazard the header above is built around. A fixture that
# signals during up.sh now covers it, and deleting this trap fails
# "[<task>/INT] interrupted DURING up.sh: no plan file is left behind".
#
# SIGTERM was never in doubt: deleting the TERM trap fails the plan-file
# assertions directly, because bash's default action kills this shell, no arm
# runs, and the half-written plan SURVIVES.
#
# An earlier version of this comment asserted the OPPOSITE as measured. That
# reading came from a harness that ran the script as a background job WITHOUT
# job control, where SIGINT is set to IGNORE (SigIgn 0x6) and never arrived at
# all. The measurement was of the harness, not the script — which is the risk
# every "measured" claim carries when the instrument is not itself checked.
trap 'rm -f "$PLAN_OUT" 2>/dev/null; exit 130' INT
trap 'rm -f "$PLAN_OUT" 2>/dev/null; exit 143' TERM

# The ANNOUNCED command is the command. It omitted `-detailed-exitcode`
# and `-var input_file=...` — an operator-facing record of what ran that
# did not match what ran, and nothing asserted the two agreed.
echo "destroy: $IAC plan -destroy -input=false -detailed-exitcode -out=$PLAN_OUT -var input_file=$INPUT"
"$IAC" plan -destroy -input=false -detailed-exitcode -out="$PLAN_OUT" \
  -var "input_file=$INPUT"
PLAN_RC=$?
case "$PLAN_RC" in
  0) echo "destroy: nothing to destroy — the state is already empty." ;;
  2) echo "destroy: this plan DESTROYS everything in the state. Review it above." ;;
  *)
    rm -f "$PLAN_OUT" 2>/dev/null
    echo "destroy: FAILED — $IAC plan exited $PLAN_RC (see the output above)." >&2
    # A SIGNAL DEATH IS PROPAGATED, not flattened to 1 — but this is the
    # RESIDUAL case, not the Ctrl-C path. Measured: on Ctrl-C the trap above
    # fires first and this arm is never reached. What reaches it is a child
    # signalled while the shell is not — terraform being OOM-killed, say.
    # Propagating keeps a killed plan distinguishable from a broken one, which
    # is what M-11's CI will read. Safe against collision: `plan
    # -detailed-exitcode` returns only 0/1/2, and bash's own exec failures are
    # 126/127, so nothing below 128 is ambiguous.
    if [ "$PLAN_RC" -ge 128 ]; then exit "$PLAN_RC"; fi
    exit 1
    ;;
esac

# ---- hand it to the gate ----------------------------------------------------
# Everything below this line is U8's decision, not this script's:
# confirmDestroy, the fail-fast in CI, and the interactive re-typed
# address all live in up.sh and apply unchanged to a destroy plan.
# `INPUT="$INPUT"` is an EQUIVALENT MUTANT today and is recorded as such
# rather than counted: an INPUT that came from the environment is already
# exported and would be inherited anyway, and when it did not, this script and
# up.sh fall back to the SAME literal default. It is written explicitly
# because that agreement is a coincidence of two defaults, not a contract —
# the planner's input and the gate's input must be the same file, and if
# either default ever moves this line is what keeps them together.
INPUT="$INPUT" PLAN_OUT="$PLAN_OUT" bash scripts/up.sh
UP_RC=$?
if [ "$UP_RC" -ne 0 ]; then
  # REMOVED on refusal, not just on success. up.sh consumes the plan only
  # AFTER approval, so a U8-refused run left `destroy.tfplan` on disk — and
  # `task up PLAN_OUT=destroy.tfplan` applies it verbatim. Flipping
  # execution.confirmDestroy to true later would then tear down from a plan
  # built against OLDER state, with no re-plan in between. Verified rather
  # than assumed: the removal is checked, because a claim that the file is
  # gone is the one thing this must not get wrong (the lesson M-06's
  # `drop_plan` records).
  if [ -e "$PLAN_OUT" ]; then
    rm -f "$PLAN_OUT" 2>/dev/null
    if [ -e "$PLAN_OUT" ]; then
      echo "destroy: WARNING — could not remove the un-applied plan ($PLAN_OUT)." >&2
      echo "  delete it by hand: 'task up PLAN_OUT=$PLAN_OUT' would apply it." >&2
    fi
  fi
  echo "destroy: FAILED — scripts/up.sh exited $UP_RC (see the output above)." >&2
  # up.sh's OWN code is propagated rather than collapsed to 1, so a caller can
  # tell a U8 refusal from a broken run. M-11's CI wiring will need that
  # distinction, and flattening it here would make it unrecoverable upstream.
  exit "$UP_RC"
fi
