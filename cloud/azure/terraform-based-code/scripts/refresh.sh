#!/usr/bin/env bash
# =============================================================================
# scripts/refresh.sh — the `refresh` task (M-09, PRD §13).
#
# Drift refresh: reconcile STATE with what actually exists in Azure. This does
# NOT modify infrastructure — terraform's own help says so — but it DOES write
# state, which is why it goes through the same approval path as any other
# apply rather than rewriting state silently.
#
# IT DOES NOT RE-IMPLEMENT THE U8 GATE. It builds a plan in refresh-only mode and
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
# Writing here would mean an interrupted run left a refresh-only plan at the path
# the next `task up` applies. `refresh.tfplan` is covered by .gitignore's `*.tfplan`,
# and a pending `tfplan` is left untouched.
#
# Usage: bash scripts/refresh.sh
# =============================================================================
set -uo pipefail

if [ "$#" -gt 0 ]; then
  echo "refresh: FAILED — this task takes no positional arguments, but got: $*" >&2
  echo "  targeted work is the per-level tasks: task up:<level> (M-10/U5)." >&2
  exit 1
fi

_src_dir="${BASH_SOURCE[0]%/*}"
[ "$_src_dir" = "${BASH_SOURCE[0]}" ] && _src_dir="."
PROJECT_DIR="$(cd "$_src_dir/.." && pwd)" || {
  echo "refresh: cannot resolve the project directory from '${BASH_SOURCE[0]}'" >&2
  exit 2
}
cd "$PROJECT_DIR" || exit 2

INPUT="${INPUT:-inputs/input.example.yaml}"
PLAN_OUT="refresh.tfplan"

# ---- the IaC binary ---------------------------------------------------------
IAC=""
if command -v terraform >/dev/null 2>&1; then IAC="terraform"
elif command -v tofu >/dev/null 2>&1; then IAC="tofu"
else
  echo "refresh: FAILED — neither terraform nor tofu is on PATH." >&2
  echo "  install terraform (https://developer.hashicorp.com/terraform/install)" >&2
  echo "  or tofu (https://opentofu.org/docs/intro/install/), then re-run." >&2
  exit 1
fi
echo "refresh: using $IAC ($(command -v "$IAC"))"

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
  echo "refresh: FAILED — providers are not initialised (no .terraform/)." >&2
  echo "  run: task install   (providers from the committed lock)" >&2
  exit 1
fi
if [ ! -f ".terraform/terraform.tfstate" ]; then
  echo "refresh: FAILED — the backend is not initialised, so state cannot be read." >&2
  echo "  run: task init      (backend settings from input.yaml)" >&2
  exit 1
fi
if [ ! -f "$INPUT" ]; then
  echo "refresh: FAILED — the input file \"$INPUT\" does not exist." >&2
  echo "  pass another with: INPUT=inputs/your.yaml task refresh" >&2
  exit 1
fi
# The DELEGATION's single point of failure, checked before anything is planned:
# without up.sh there is no gate, and this task must never fall back to applying
# on its own.
if [ ! -f "scripts/up.sh" ]; then
  echo "refresh: FAILED — scripts/up.sh is missing, and this task deliberately" >&2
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
# that: signalling a run blocked in `plan` left `refresh.tfplan` on disk, and
# `task up PLAN_OUT=refresh.tfplan` applies it verbatim.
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
echo "refresh: $IAC plan -refresh-only -input=false -detailed-exitcode -out=$PLAN_OUT -var input_file=$INPUT"
"$IAC" plan -refresh-only -input=false -detailed-exitcode -out="$PLAN_OUT" \
  -var "input_file=$INPUT"
PLAN_RC=$?
case "$PLAN_RC" in
  0) echo "refresh: no drift — state already matches reality." ;;
  2) echo "refresh: DRIFT FOUND — review the refresh plan above." ;;
  *)
    rm -f "$PLAN_OUT" 2>/dev/null
    echo "refresh: FAILED — $IAC plan exited $PLAN_RC (see the output above)." >&2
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
# What up.sh is about to ask about is STATE, not infrastructure. Its prompt
# says "apply the saved plan", which is accurate but under-labelled for a
# refresh, so the operator is told what they are approving before it appears.
echo "refresh: the approval below is for a STATE update only — a refresh-only"
echo "  plan changes no infrastructure. up.sh's wording is generic."
# PARTLY DERIVED, and the split is recorded because it is not all one thing —
# including the part I first overstated: the SHAPE below was measured outside
# the suite, but saying "measured" alongside the rc-0 branch conflated that
# with in-suite coverage, and the rc-0 arm was in fact executed by no test at
# all (the stub exited 2 unconditionally, so both scripts' `0)` arms could be
# replaced with `exit 77` and stay green). The suite now exercises it.
# MEASURED with real terraform 1.15.8, BOTH directions — the drift case was
# recorded here as unmeasured for a round, and review measured it:
#   * no drift  -> rc 0, and `resource_changes` is ABSENT (not `[]`).
#   * real drift (a deleted `local_file`) -> rc 2, carrying
#     `resource_drift[].change.actions == ["delete"]` and still NO
#     `resource_changes` key; `terraform apply <that plan>` then exits 0.
# So the rc mapping above is real, and up.sh's U8 gate reads
# `resource_changes` — which a refresh-only plan does not have — so it no-ops
# and U1's approval is the only gate that fires. That is the designed
# behaviour and it is now derived rather than asserted.
#
# NO KEY LIST OR COUNT IS QUOTED, and this comment has now been wrong TWICE
# for the same reason. An earlier version said the document "carried only
# applyable/complete/format_version" — false. Its replacement said "9 keys (10
# with drift)" — also false: measured on terraform v1.15.8, drift adds nothing,
# because `resource_drift` REPLACES `prior_state`, so the key count is the same
# either way. The load-bearing fact was never the list or the count: it is that
# `resource_changes` is ABSENT, which is what up.sh's U8 gate reads. Each
# attempt to say more than that added a claim the code does not depend on and
# got it wrong.
# `INPUT="$INPUT"` is an EQUIVALENT MUTANT today and is recorded as such
# rather than counted: an INPUT that came from the environment is already
# exported and would be inherited anyway, and when it did not, this script and
# up.sh fall back to the SAME literal default. It is written explicitly because
# that agreement is a coincidence of two defaults, not a contract. (The same
# note is on scripts/destroy.sh; it was there and not here, so the next
# reviewer had to re-derive it.)
INPUT="$INPUT" PLAN_OUT="$PLAN_OUT" bash scripts/up.sh
UP_RC=$?
if [ "$UP_RC" -ne 0 ]; then
  # REMOVED on refusal, not just on success. up.sh consumes the plan only
  # AFTER approval, so a U8-refused run left `refresh.tfplan` on disk — and
  # `task up PLAN_OUT=refresh.tfplan` applies it verbatim. Flipping
  # execution.confirmDestroy to true later would then tear down from a plan
  # built against OLDER state, with no re-plan in between. Verified rather
  # than assumed: the removal is checked, because a claim that the file is
  # gone is the one thing this must not get wrong (the lesson M-06's
  # `drop_plan` records).
  if [ -e "$PLAN_OUT" ]; then
    rm -f "$PLAN_OUT" 2>/dev/null
    if [ -e "$PLAN_OUT" ]; then
      echo "refresh: WARNING — could not remove the un-applied plan ($PLAN_OUT)." >&2
      echo "  delete it by hand: 'task up PLAN_OUT=$PLAN_OUT' would apply it." >&2
    fi
  fi
  echo "refresh: FAILED — scripts/up.sh exited $UP_RC (see the output above)." >&2
  # up.sh's OWN code is propagated rather than collapsed to 1, so a caller can
  # tell a U8 refusal from a broken run. M-11's CI wiring will need that
  # distinction, and flattening it here would make it unrecoverable upstream.
  exit "$UP_RC"
fi
