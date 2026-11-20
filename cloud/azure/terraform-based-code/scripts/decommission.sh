#!/usr/bin/env bash
# =============================================================================
# scripts/decommission.sh — Tracker O-06 / PRD.md:325:
#   `decommission` (apply the `lifecycle.delete:true` set with the U8 guard)
#
# WHAT THIS DOES *NOT* DO, AND WHY THAT IS THE DESIGN. It does not destroy
# anything itself, and it never calls `terraform apply`. Under DL-16 (O-01/O-03)
# each level's module `count` is already driven by its resolved lifecycle
# intent, so a level with `delete: true` resolves to count 0 and `terraform
# plan` ALREADY proposes its destruction. A decommission is therefore an
# ordinary plan+apply, and the gates that must run -- U8's destroy
# confirmation and the U6 approval walk -- already live in scripts/up.sh.
# Re-implementing either here would give the rule a second home, and this repo
# has measured twice what that costs: O-03's hardcoded edge list drifted from
# validation.tf's graph and silently omitted the conditional aks->egress edge,
# and O-05's review found the same shape waiting in a second destroy guard.
#
# SO WHAT IS THE TASK FOR? Three things a bare `task plan && task up` does not
# give you:
#   1. It REFUSES when no level is marked for deletion, instead of planning a
#      no-op and exiting 0. `retain.sh` learned this the hard way (its F1): a
#      state-changing command that succeeds having done nothing is
#      indistinguishable, to the operator, from one that worked.
#   2. It REFUSES a DL-16 create&&delete CONFLICT -- not every config
#      `terraform plan` would reject, which is what this said (round-4 F4).
#      O-02 also rejects ORPHANED decommission-dependents at plan time, and
#      `retain.sh` reads `local._lifecycle_requires` for exactly that; this
#      script requests only `local.lifecycle_resolved`. So `delete: true` on
#      `network` under a live `aks` passes HERE and fails in `plan.sh` --
#      safe (nothing is applied) but later and with a less specific message
#      than the sibling script gives. The Taskfile `desc` already scopes this
#      correctly; the header did not. `terraform console`
#      evaluates locals only -- it does NOT run `terraform_data.validation` --
#      so without this check the task would act on a conflict the real plan
#      rejects. retain.sh carries the identical check for the identical reason.
#   3. It NAMES the levels that are about to be destroyed, before anything
#      runs, so "decommission" is never a word the operator types without
#      seeing what it covers.
#
# THE INTENTS COME FROM TERRAFORM, NOT FROM A LIST HERE. `local.lifecycle_
# resolved` is the same map validation.tf's preconditions and retain.sh read,
# so the set cannot drift out of this mirror.
# =============================================================================
set -uo pipefail

DRY_RUN=0
for __a in "$@"; do
  case "$__a" in
    --dry-run) DRY_RUN=1 ;;
    *) echo "decommission: FAILED — unknown argument \"$__a\"." >&2
       echo "  usage: task decommission [-- --dry-run]" >&2
       exit 1 ;;
  esac
done

_src_dir="${BASH_SOURCE[0]%/*}"
[ "$_src_dir" = "${BASH_SOURCE[0]}" ] && _src_dir="."
PROJECT_DIR="$(cd "$_src_dir/.." && pwd)" || {
  echo "decommission: cannot resolve the project directory." >&2; exit 2; }
cd "$PROJECT_DIR" || exit 2

INPUT="${INPUT:-inputs/input.example.yaml}"

IAC=""
for c in terraform tofu; do command -v "$c" >/dev/null 2>&1 && { IAC="$c"; break; }; done
if [ -z "$IAC" ]; then
  echo "decommission: FAILED — neither terraform nor tofu is on PATH." >&2; exit 1
fi
if ! command -v jq >/dev/null 2>&1; then
  echo "decommission: FAILED — jq is required to read the resolved intents." >&2; exit 1
fi

# ---- resolve the lifecycle intents ------------------------------------------
RESOLVED="$(printf 'jsonencode(local.lifecycle_resolved)\n' \
            | "$IAC" console -var "input_file=$INPUT" 2>/dev/null | tr -d '\n')"
# EQUIVALENT MUTANT, RECORDED NOT COUNTED (R-30). Deleting this guard leaves
# the suite green, because an empty payload then falls through to the
# `type == "object"` check below, which refuses it anyway. Kept because the
# message here names the actual cause ("could not evaluate ... run task init")
# where the shape check would report a misleading one.
if [ -z "$RESOLVED" ]; then
  echo "decommission: FAILED — could not evaluate local.lifecycle_resolved." >&2
  echo "  is the workspace initialised?  run: task init" >&2
  exit 1
fi
# `terraform console` returns a JSON *string literal*; decode it. A stub or a
# future console returning JSON directly falls through unchanged.
PAYLOAD="$(printf '%s' "$RESOLVED" | jq -r 'fromjson' 2>/dev/null)"
[ -z "$PAYLOAD" ] && PAYLOAD="$RESOLVED"
if ! printf '%s' "$PAYLOAD" | jq -e 'type == "object"' >/dev/null 2>&1; then
  echo "decommission: FAILED — the lifecycle payload is not an object." >&2
  echo "  refusing to guess which levels are marked for deletion." >&2
  exit 1
fi
# EVERY ENTRY MUST CARRY BOOLEAN create/delete (round-1 F9). Without this, a
# future rename in lifecycle.tf -- `delete` becoming `destroy`, say -- still
# parses as a valid object, selects nothing, and the operator is told "no level
# is marked for deletion: set lifecycle.delete: true", which sends them to edit
# a config that is already correct. Fails closed either way; the difference is
# whether the message names the real cause. retain.sh:89-104 records the same
# lesson about a mirror drifting silently.
if ! printf '%s' "$PAYLOAD" | jq -e '
      to_entries | all(.value | (.create | type == "boolean")
                              and (.delete | type == "boolean"))' >/dev/null 2>&1; then
  echo "decommission: FAILED — the resolved lifecycle map has an unexpected SHAPE:" >&2
  echo "  every level must carry boolean create/delete. This is a config/code" >&2
  echo "  mismatch (did lifecycle.tf rename a key?), NOT something to fix in" >&2
  echo "  $INPUT. Refusing rather than reporting 'nothing to decommission'." >&2
  exit 1
fi

# ---- refuse a config terraform plan would reject (DL-16 conflict) -----------
CONFLICTS="$(printf '%s' "$PAYLOAD" | jq -r '
  [ to_entries[] | select(.value.intent == "conflict") | .key ] | join(", ")' 2>/dev/null)"
if [ -n "$CONFLICTS" ]; then
  echo "decommission: FAILED — these levels set BOTH create:true and delete:true: $CONFLICTS" >&2
  echo "  that is a DL-16 conflict and 'terraform plan' rejects it, so acting" >&2
  echo "  on it here would move state the real plan refuses to touch." >&2
  echo "  fix lifecycle.{create,delete} in $INPUT, then re-run." >&2
  exit 1
fi

# ---- the decommission set ----------------------------------------------------
DOOMED="$(printf '%s' "$PAYLOAD" | jq -r '
  [ to_entries[] | select(.value.delete == true) | .key ] | .[]' 2>/dev/null)"
COUNT=0
while IFS= read -r _l; do [ -n "$_l" ] && COUNT=$((COUNT + 1)); done <<<"$DOOMED"

if [ "$COUNT" -eq 0 ]; then
  # NOT exit 0. See the header: a state-changing task that succeeds having done
  # nothing reads exactly like one that worked.
  echo "decommission: FAILED — no level is marked for deletion, so there is" >&2
  echo "  nothing to decommission and this would have been a silent no-op." >&2
  echo "  set lifecycle.delete: true on the level(s) you mean to tear down in" >&2
  echo "  $INPUT, then re-run. (enabled:false RETAINS — only delete:true" >&2
  echo "  destroys; see 'task retain' for the retain path.)" >&2
  exit 1
fi

echo "decommission: $COUNT level(s) marked for DELETION in $INPUT:"
while IFS= read -r _l; do [ -n "$_l" ] && echo "    $_l"; done <<<"$DOOMED"
echo "decommission: their modules resolve to count 0 (DL-16), so the plan below"
echo "  proposes destroying everything they own. U8's destroy confirmation and"
echo "  the U6 approval walk both run inside 'task up' — this task does not"
echo "  destroy anything itself and never calls 'terraform apply'."
# SAY THAT IT IS A FULL CONVERGE (round-1 F6). PRD.md:325 says "apply the
# lifecycle.delete:true SET", but this plans and applies the WHOLE
# configuration, so levels marked `present` can be CREATED or UPDATED in the
# same run. That is the only safe shape available -- a scoped apply would need
# -target, and a targeted destroy is the exceptional path `up --partial` gates
# twice (R-58), not the routine one -- but the operator must be told, not left
# to infer it from "decommission".
echo "decommission: NOTE — this applies the WHOLE plan, not only the deletions."
echo "  Other levels may be CREATED or UPDATED in the same run. Read the plan"
echo "  'task up' shows you before approving it."

# IN CI THIS NEEDS execution.confirmDestroy: true (round-1 F13). With
# humanInteraction:false and confirmDestroy:false, up.sh's U8 fails fast on any
# delete -- correctly, but a pipeline operator needs to know that BEFORE the
# run, not from the failure.
echo "decommission: unattended? U8 needs execution.confirmDestroy: true when"
echo "  execution.humanInteraction is false, or 'task up' will refuse the"
echo "  destroy rather than perform it."

if [ "$DRY_RUN" -eq 1 ]; then
  echo "decommission: --dry-run — stopping here. Nothing was planned or applied."
  exit 0
fi

# ---- delegate: plan, then up (which carries U8 + the approval walk) ----------
echo "decommission: task plan   (writes the plan this will apply)"
if ! bash scripts/plan.sh; then
  echo "decommission: FAILED — the plan failed; nothing was applied." >&2
  exit 1
fi
echo "decommission: task up     (U8 destroy guard + U6 approval run there)"
if ! bash scripts/up.sh; then
  echo "decommission: ABORTED — 'up' did not apply; nothing was destroyed." >&2
  exit 1
fi
# NOT "complete" UNCONDITIONALLY (round-1 F10). The COUNT==0 refusal above
# covers "nothing is MARKED", not "nothing was actually destroyed" -- a level
# already gone, or never created, yields a no-change plan that `up` applies
# happily. Reporting a completed teardown then re-arms the very defect
# retain.sh's F1 is about, one layer down. The wording names what was APPLIED
# rather than asserting an outcome this script cannot observe.
echo "decommission: 'task up' finished for the plan above. That plan may have"
echo "  destroyed nothing if those levels were already gone — read what 'up'"
echo "  printed, then 'task output' to see what remains."
