#!/usr/bin/env bash
# =============================================================================
# scripts/up_level.sh — the `up:<level>` targeted tasks (M-10, PRD §10 U5).
#
# Builds a plan scoped to ONE level with `-target=module.<level>` and hands it
# to `scripts/up.sh`. Usage: bash scripts/up_level.sh <level>
#
# IT DOES NOT RE-IMPLEMENT THE U1/U8 GATE, for the same reason M-09's tasks do
# not: `scripts/up.sh` (M-07) carries the gate that a long series of review
# rounds hardened, each closing one more route to an ungated apply, and a second
# copy of that logic here would be the most dangerous thing this item could
# contain. So the plan is built, and the decision about whether to apply it
# stays in exactly one place. This matters MORE here, not less: a targeted plan
# is the one shape where "apply what you reviewed" can silently mean "apply part
# of what you reviewed".
#
# WHY TARGETING IS A BRING-UP AND REPAIR TOOL, NOT A WORKFLOW (PRD §10 U5).
# `-target` prunes the graph. Terraform itself prints a warning saying the
# resulting state may be incomplete and that targeting is intended for
# recovering from errors — this script says the same thing in this repo's terms
# BEFORE it plans, because a caveat an operator reads after the apply is not a
# caveat. Steady state is `task plan && task up` over the whole graph.
#
# ITS OWN PLAN FILE, per level (`up_<level>.tfplan`), and that is a safety
# property rather than tidiness. `scripts/up.sh` applies whatever `PLAN_OUT`
# names, defaulting to `tfplan`. Writing a TARGETED plan there would leave the
# next `task up` applying a partial graph under the name of a full one — the
# M-09 hazard, with a worse payload. Every `up_*.tfplan` is covered by
# .gitignore's `*.tfplan`, and a pending `tfplan` is left untouched.
#
# THE LEVEL SET AND THE ADDRESSES ARE DERIVED from main.tf's `module "<name>"`
# blocks, not from a list someone remembered. `remote_dns` is the module name;
# CLAUDE.md names that level `remote-dns`, so both spellings are accepted and
# normalised to the module address. An UNKNOWN level is refused rather than
# passed through, because `-target=module.netwrok` is not an error to terraform:
# it matches nothing, plans nothing, and exits 0 — which would read as "that
# level is already converged" while nothing had been done.
# =============================================================================
set -uo pipefail

# THE LEVELS, in bring-up order. The SET is anchored: tests/test_m10_up_level.sh
# derives main.tf's `module "<name>"` blocks and requires this list to be
# exactly that set, so renaming or adding a module fails there rather than
# silently reporting a never-built level as "already converged".
#
# THE ORDER IS ALSO ANCHORED, edge by edge. The suite derives main.tf's
# inter-module references (comments stripped — the identity block mentions
# `module.access` in prose, and reading that as an edge invents a cycle) and
# requires every one of them to run forwards in this list: access<-aks,
# aks<-identity, aks<-network, bastion<-network, egress<-network,
# identity<-network, remote_dns<-network. Before that check existed, reordering
# all three texts that carry this list to put aks BEFORE identity passed the
# whole suite, despite main.tf giving module "aks" an explicit
# `depends_on = [..., module.identity]`.
#
# ONE CONSTRAINT REMAINS INVISIBLE TO THE GRAPH, so terraform will not stop you
# violating it and no stub here can falsify it: egress must precede aks because
# under `userDefinedRouting` the route table has to be associated with the node
# subnet before the cluster is created, while `local.outbound_type` is derived
# from `local.egress.enabled` — an INPUT value — so it resolves the same whether
# or not egress has been applied, and module "aks" holds no reference to
# module.egress.
#
# TWO EARLIER VERSIONS OF THIS COMMENT WERE WRONG, in opposite directions, and
# both are worth recording. The first claimed the whole order was derived from
# the references when nothing read main.tf at all. The second "corrected" that
# by adding a second unfalsifiable constraint — that network must be first
# because nothing has a graph edge to the RESOURCE GROUP. That is false: module
# "identity" takes `vnet_id = module.network[0].vnet_id`, and the VNet depends
# on `azurerm_resource_group.this`, so the edge exists transitively and
# `-target=module.identity` plans the RG and VNet too. What is true is narrower
# and is NOT about ordering these levels: six of the seven modules USED TO take
# `resource_group_name` as a STRING from `local.config.resourceGroup` (all but
# `access`, which is passed none and creates only a role assignment scoped to the
# cluster id plus the CA policy), so a resource using only that string was not
# itself ordered after the RG — a whole-graph concern, not a targeting one.
# ("Each module" was the first wording and was wrong: derived with
# `awk '/^module "/{n=$2} /resource_group_name/{print n}' main.tf | sort -u`.)
# It was tracked as R-36 and is now **CLOSED by N-04**: `local.rg_name` reads the
# name out of module.network's `rg_name` OUTPUT and the five consumer modules pass
# that, leaving only `modules/network` on the literal because it creates the RG.
# This paragraph is kept rather than deleted because the targeting claim above it
# is still the thing this file needs to say; only the R-36 half went stale.
LEVEL_ORDER="network identity egress aks bastion access remote_dns"

if [ "$#" -ne 1 ]; then
  if [ "$#" -eq 0 ]; then
    echo "up:<level>: FAILED — no level given." >&2
  else
    echo "up:<level>: FAILED — exactly one level, but got $#: $*" >&2
    echo "  Targeting several levels at once is not this task: run them in" >&2
    echo "  dependency order (task up:incremental), or one task at a time." >&2
  fi
  echo "  levels: $LEVEL_ORDER" >&2
  echo "  e.g. task up:network   (or: bash scripts/up_level.sh network)" >&2
  exit 1
fi

# `remote-dns` -> `remote_dns`. Done before validation so the error message
# quotes what the operator typed, not a half-normalised version of it.
LEVEL_RAW="$1"
LEVEL="${LEVEL_RAW//-/_}"

_known=0
for _l in $LEVEL_ORDER; do [ "$_l" = "$LEVEL" ] && _known=1; done
if [ "$_known" -ne 1 ]; then
  echo "up:<level>: FAILED — '$LEVEL_RAW' is not a level of this deployment." >&2
  echo "  levels: $LEVEL_ORDER" >&2
  echo "  (each is a module in main.tf; 'remote-dns' and 'remote_dns' both work.)" >&2
  echo "  Refused rather than passed through: terraform accepts an unmatched" >&2
  echo "  -target, plans nothing and exits 0, which reads as 'already done'." >&2
  exit 1
fi

_src_dir="${BASH_SOURCE[0]%/*}"
[ "$_src_dir" = "${BASH_SOURCE[0]}" ] && _src_dir="."
PROJECT_DIR="$(cd "$_src_dir/.." && pwd)" || {
  echo "up:$LEVEL: cannot resolve the project directory from '${BASH_SOURCE[0]}'" >&2
  exit 2
}
cd "$PROJECT_DIR" || exit 2

INPUT="${INPUT:-inputs/input.example.yaml}"
# HARDCODED, not `${PLAN_OUT:-...}`: see the header. An operator exporting
# PLAN_OUT for up.sh must not thereby redirect a targeted plan onto the path a
# whole-graph `task up` applies.
PLAN_OUT="up_$LEVEL.tfplan"

# ---- the IaC binary ---------------------------------------------------------
IAC=""
if command -v terraform >/dev/null 2>&1; then IAC="terraform"
elif command -v tofu >/dev/null 2>&1; then IAC="tofu"
else
  echo "up:$LEVEL: FAILED — neither terraform nor tofu is on PATH." >&2
  echo "  install terraform (https://developer.hashicorp.com/terraform/install)" >&2
  echo "  or tofu (https://opentofu.org/docs/intro/install/), then re-run." >&2
  exit 1
fi
echo "up:$LEVEL: using $IAC ($(command -v "$IAC"))"

# ---- preconditions ----------------------------------------------------------
# Providers and the backend are initialised by DIFFERENT tasks, so `.terraform/`
# alone does not imply both: `task install` runs `init -backend=false` and
# leaves no `.terraform/terraform.tfstate`. Each guard names exactly one remedy
# — asserted, because with no `.terraform/` the backend guard below would also
# fire and two remedies in one failure is how an operator runs the wrong one.
if [ ! -d ".terraform" ]; then
  echo "up:$LEVEL: FAILED — providers are not initialised (no .terraform/)." >&2
  echo "  run: task install   (providers from the committed lock)" >&2
  exit 1
fi
if [ ! -f ".terraform/terraform.tfstate" ]; then
  echo "up:$LEVEL: FAILED — the backend is not initialised, so there is no" >&2
  echo "  state to converge this level against." >&2
  echo "  run: task init      (backend settings from input.yaml)" >&2
  exit 1
fi
if [ ! -f "$INPUT" ]; then
  echo "up:$LEVEL: FAILED — the input file \"$INPUT\" does not exist." >&2
  echo "  pass another with: INPUT=inputs/your.yaml task up:$LEVEL" >&2
  exit 1
fi
# The GATE's own script, checked before planning. Without this the task builds a
# targeted plan and only then discovers it has nothing to hand it to — leaving a
# partial-graph plan on disk with no gate in sight.
if [ ! -f "scripts/up.sh" ]; then
  echo "up:$LEVEL: FAILED — scripts/up.sh is missing, and this task deliberately" >&2
  echo "  does not apply on its own: up.sh is where the U1/U8 gate lives." >&2
  echo "  It is Tracker M-07's deliverable. Restore it before re-running." >&2
  exit 1
fi

# ---- the caveat, BEFORE the plan -------------------------------------------
# PRD §10 U5 asks for targeting to be "documented with the caveat that
# steady-state applies the full graph". Printed here rather than in a README
# only, because this is where someone is about to do it.
echo "up:$LEVEL: TARGETED apply — scoped to module.$LEVEL."
echo "  Targeting prunes the graph DOWNSTREAM only. $IAC also plans everything"
echo "  this level DEPENDS ON, so a targeted apply can create MORE than the"
echo "  level you named; what it does not do is update the resources that"
echo "  depend on this one. Either way the resulting state can be incomplete,"
echo "  which is why $IAC prints its own \"Resource targeting is in effect\""
echo "  warning. This is for incremental bring-up and repair. Steady state is"
echo "  the full graph: task plan && task up."

# ---- plan -------------------------------------------------------------------
# Traps armed BEFORE the plan, because that is when the file first exists and
# when a Ctrl-C is likely. Split INT/TERM arms so the exit code carries
# 128+signo. The INT arm is redundant DURING the plan (the signal reaches the
# plan child, which fails, and the failure arm below removes the file) but is
# the sole cleanup for a signal arriving outside it — during up.sh's prompt,
# which is the longest and likeliest Ctrl-C window in real operation, since
# up.sh has no trap of its own. SIGTERM is not symmetric: bash's default action
# kills this shell, no arm runs, and a partial-graph plan would SURVIVE.
trap 'rm -f "$PLAN_OUT" 2>/dev/null; exit 130' INT
trap 'rm -f "$PLAN_OUT" 2>/dev/null; exit 143' TERM

# The ANNOUNCED command is the command, in full — flags, plan file and input.
echo "up:$LEVEL: $IAC plan -target=module.$LEVEL -input=false -detailed-exitcode -out=$PLAN_OUT -var input_file=$INPUT"
"$IAC" plan -target="module.$LEVEL" -input=false -detailed-exitcode -out="$PLAN_OUT" \
  -var "input_file=$INPUT"
PLAN_RC=$?
case "$PLAN_RC" in
  0)
    # A SUCCESS, and the message has to say why there was nothing to do, because
    # two very different situations land here: the level is already converged,
    # or the level is switched OFF. `lifecycle.create:false` (or `enabled:false`)
    # makes the module `count = 0`, so `-target=module.<level>` matches nothing
    # and terraform exits 0 having planned nothing — identical output to
    # "already converged" unless this line distinguishes them.
    echo "up:$LEVEL: nothing to do — module.$LEVEL is already converged, OR this"
    echo "  level is switched off in $INPUT (lifecycle.create:false / enabled:false"
    echo "  makes the module count 0, so there is nothing for -target to match)."
    ;;
  2) echo "up:$LEVEL: changes to apply for module.$LEVEL — review the plan above." ;;
  *)
    rm -f "$PLAN_OUT" 2>/dev/null
    echo "up:$LEVEL: FAILED — $IAC plan exited $PLAN_RC (see the output above)." >&2
    # A signal death is propagated rather than flattened to 1, so a killed plan
    # stays distinguishable from a broken one for M-11's CI. This is the
    # RESIDUAL case, not the Ctrl-C path: on Ctrl-C the trap above fires first.
    # Safe against collision — `plan -detailed-exitcode` returns only 0/1/2 and
    # bash's exec failures are 126/127, so nothing below 128 is ambiguous.
    if [ "$PLAN_RC" -ge 128 ]; then exit "$PLAN_RC"; fi
    exit 1
    ;;
esac

# ---- hand it to the gate ----------------------------------------------------
# up.sh's prompt says "apply the saved plan", which is accurate but silent about
# the scope — so the operator is told what they are approving before it appears.
echo "up:$LEVEL: the approval below is for a TARGETED plan (module.$LEVEL only)."
echo "  up.sh's wording is generic; the scope is this level, not the deployment."
INPUT="$INPUT" PLAN_OUT="$PLAN_OUT" bash scripts/up.sh
UP_RC=$?
if [ "$UP_RC" -ne 0 ]; then
  # The plan does not survive a refused or failed apply: up.sh consumes it on
  # success and on failure, but a refusal (U8 fail-fast, no tty) returns before
  # that — and a targeted plan left on disk is the hazard this script's own
  # filename choice exists to avoid.
  if [ -e "$PLAN_OUT" ]; then
    rm -f "$PLAN_OUT" 2>/dev/null
    if [ -e "$PLAN_OUT" ]; then
      echo "up:$LEVEL: WARNING — could not remove $PLAN_OUT; delete it before" >&2
      echo "  the next 'task up', which would otherwise apply a PARTIAL graph." >&2
    fi
  fi
  echo "up:$LEVEL: FAILED — scripts/up.sh exited $UP_RC (see the output above)." >&2
  exit "$UP_RC"
fi
