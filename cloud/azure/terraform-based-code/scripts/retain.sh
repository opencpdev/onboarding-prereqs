#!/usr/bin/env bash
# =============================================================================
# scripts/retain.sh — the `retain` task (O-03, PRD DL-16).
#
# RETAIN means: stop MANAGING a level, leave the resources standing in Azure.
# It is the third DL-16 intent (`create:false, delete:false`), and the only one
# that has no declarative expression in this design.
#
# WHY `terraform state rm` AND NOT A `removed {}` BLOCK. The Tracker and PRD
# originally specified `removed { lifecycle { destroy = false } }`. MEASURED at
# O-03 on Terraform v1.15.8 and OpenTofu v1.12.5, that cannot work here:
#
#   1. A `removed {}` block is MUTUALLY EXCLUSIVE with the module block it
#      names. With both present Terraform stops with
#      `Error: Removed module still exists ... but it is still declared in
#      configuration`. `removed {}` describes a config-EDIT workflow -- you
#      delete the block from the file -- so it cannot be driven from input.yaml,
#      where the module block must stay and only `count` varies.
#   2. `removed {}` also REJECTS `for_each` (`An argument named "for_each" is
#      not expected here`), so it cannot be generated per level either.
#
# PRD DL-16 already offered `terraform state rm` as the alternative; the spec
# was corrected at O-03 to make it the primary. See CLAUDE.md's hard rule.
#
# NOT DESTRUCTIVE, AND THAT IS WHY IT HAS ITS OWN TASK. Nothing in Azure is
# touched. The risk is the opposite of `destroy`: afterwards Terraform no longer
# knows about those resources, so a later `up` would try to CREATE them again
# and collide with what is already there. That is a real footgun, so this script
# prints exactly what it will forget before doing it (see the note below on
# why that is not the same as asking).
#
# IDEMPOTENT. An address already absent from state is skipped, not an error, so
# a re-run after a partial failure is safe.
#
# NO CONFIRMATION PROMPT YET, and this header used to overclaim by saying it
# "refuses to guess" -- it prints what it will forget and then mutates state
# without asking. CLAUDE.md's per-item human-in-loop rule (execution.humanInteraction)
# should gate this the way `up` is gated; that routing is O-06's item and is
# recorded there rather than half-built here. Until then `--dry-run` is the
# preview, and it is the honest description of what this script does.
#
# Usage: bash scripts/retain.sh [--dry-run]
# =============================================================================
set -uo pipefail

DRY_RUN=0
for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=1 ;;
    *) echo "retain: FAILED — unknown argument \"$arg\" (accepts --dry-run only)." >&2; exit 2 ;;
  esac
done

WORK_ERR="$(mktemp "${TMPDIR:-/tmp}/retain-stderr.XXXXXX")"
trap 'rm -f "$WORK_ERR"' EXIT

IAC=""
if command -v terraform >/dev/null 2>&1; then IAC="terraform"
elif command -v tofu >/dev/null 2>&1; then IAC="tofu"
else
  echo "retain: FAILED — neither terraform nor tofu is on PATH." >&2
  exit 1
fi

INPUT="${INPUT:-inputs/input.example.yaml}"
if [ ! -f "$INPUT" ]; then
  echo "retain: FAILED — the input file \"$INPUT\" does not exist." >&2
  echo "  pass another with: INPUT=inputs/your.yaml task retain" >&2
  exit 1
fi

# THE INTENTS COME FROM CONFIG, NOT FROM STATE, and that distinction is the
# whole correctness of this script. An earlier version read
# `terraform output -json lifecycle_resolved`, which returns the value recorded
# at the LAST APPLY. MEASURED: with state applied as `present` and the config
# since edited to `retain`, `terraform output` still said "present" while
# `terraform console` said "retain". So the filter selected NOTHING at exactly
# the moment retain was needed -- the operator edits input.yaml, runs this, and
# it reports success having done nothing. `terraform console` evaluates the
# CONFIG, which is where the operator's edit lives.
# ASKED FOR JSON, NOT HCL, AND KEYED ON `intent` -- both deliberate.
# An earlier version parsed console's HCL with
# `grep -oE '"[a-z_]+" *= *\{[^}]*"retain"'`. Two defects: `[^}]*` cannot cross
# a nested `}`, so ANY future sub-object sorting before `intent` made the whole
# filter select NOTHING (demonstrated by review: adding
# `detail = { scope = "level" }` produced "nothing to do", rc 0) -- which is
# F1's silent-no-op failure re-armed; and matching the bare string "retain"
# anywhere in the object was not, despite a comment claiming otherwise,
# anchored on the intent KEY. `jsonencode` makes the shape irrelevant and `jq`
# selects on the key by name.
# THE DEPENDENCY EDGES COME FROM TERRAFORM, NOT FROM A LIST IN THIS SCRIPT.
# `local._lifecycle_requires` is the SAME map validation.tf's preconditions walk,
# so the edge SET cannot drift out of this mirror. It drifted exactly once and
# that was enough: the hardcoded list carried 7 edges and silently omitted the
# CONDITIONAL `aks -> egress` edge (DL-6), so with egress retained under a live
# cluster this script printed "forgetting module.egress[0]", wrote it to the rm
# log, exited 0 and reassured the operator -- while `terraform plan` REJECTED
# that very config. That is verbatim the failure the comment below records as
# fixed, surviving on the one edge the list forgot.
# The RULES (which comparisons constitute a refusal) are still a mirror and are
# still hand-maintained; only the GRAPH is now derived.
RESOLVED="$(printf 'jsonencode({resolved = local.lifecycle_resolved, requires = local._lifecycle_requires})\n' | "$IAC" console -var "input_file=$INPUT" 2>/dev/null | tr -d '\n')"
if [ -z "$RESOLVED" ]; then
  echo "retain: FAILED — could not evaluate local.lifecycle_resolved from the config." >&2
  echo "  is the workspace initialised?  run: task init   (then: task retain)" >&2
  exit 1
fi

if ! command -v jq >/dev/null 2>&1; then
  echo "retain: FAILED — jq is required to read the resolved intents." >&2
  exit 1
fi

# console wraps the JSON in an HCL string literal, so unwrap it, then select on
# the `intent` KEY -- structure-independent, and a level NAMED "retain" cannot
# match because the test is on the value of that key.
# REFUSE ON A CONFLICT. `terraform console` evaluates locals only -- it does NOT
# run `terraform_data.validation`, so this script would otherwise act on configs
# `terraform plan` REJECTS. Measured by review: against a DL-16 conflict fixture
# the script still selected a level and would have removed it from state. A
# state-mutating command that ignores the gates guarding state is exactly the
# wrong shape, so the conflict intent is checked here explicitly.
# ONE UNWRAP, NOT A CHAIN OF sed. `terraform console` returns a JSON *string
# literal*; `jq fromjson` decodes it, escapes and all. The previous
# `sed -e 's/^"//' -e 's/"$//' -e 's/\\"/"/g'` was fragile and -- measured by
# review -- was exercised by ZERO test fixtures, because those fixtures were
# bare JSON with the wrapper already hand-trimmed off.
PAYLOAD="$(printf '%s' "$RESOLVED" | jq -r 'fromjson' 2>/dev/null)"
if [ -z "$PAYLOAD" ]; then
  # not a string literal (a stub, or a future console that returns JSON
  # directly) -- fall back to the payload as-is rather than failing.
  PAYLOAD="$RESOLVED"
fi

# SPLIT THE TWO HALVES, AND FAIL CLOSED IF EITHER IS ABSENT. An older payload
# shape (the bare resolved map) would leave `requires` empty; continuing with an
# empty edge set would silently disable every dependency refusal below and leave
# only the conflict check -- which is precisely the one-gate-of-three state that
# shipped for a round. "I cannot read the graph" must mean stop, never "there is
# no graph".
JSON="$(printf '%s' "$PAYLOAD" | jq -c '.resolved' 2>/dev/null)"
REQ="$(printf '%s' "$PAYLOAD" | jq -c '.requires' 2>/dev/null)"
if [ -z "$JSON" ] || [ "$JSON" = "null" ] || [ -z "$REQ" ] || [ "$REQ" = "null" ]; then
  echo "retain: FAILED — could not read the resolved intents and the dependency graph." >&2
  echo "  expected {\"resolved\": {...}, \"requires\": {...}} from \`$IAC console\`." >&2
  echo "  is the workspace initialised?  run: task init   (then: task retain)" >&2
  exit 1
fi

# REFUSE ON ANY CONFIG THE PLAN WOULD REJECT. `terraform console` evaluates
# locals only -- it does NOT run `terraform_data.validation` -- so without this
# the script mutates state for configs `terraform plan` refuses.
#
# THIS CHECKED ONLY `conflict` FOR ONE ROUND, while both this comment and the
# operator guide claimed it covered "configs terraform plan rejects". Measured:
# with `network=retain, aks=present` -- rejected by the R-40 gate THIS ITEM
# ADDED -- the script still forgot `module.network[0]`, exited 0, and closed by
# reassuring the operator nothing would be planned. They were left with network
# forgotten AND a config that cannot plan.
#
# All three gates are MIRRORED here from the same resolved map AND the same
# dependency graph the preconditions read, so the two cannot disagree about
# either intent or edges. It is still a mirror of the RULES, not the gate: a NEW
# KIND of precondition in validation.tf will not appear here automatically.
# Known coupling, and why the guide states the rationale rather than enumerating
# gates. What is no longer possible is the edge-set drift that shipped once.
REFUSALS=""
# `//` IS NOT A DEFAULT-IF-MISSING OPERATOR. jq's alternative operator treats
# BOTH null and **false** as empty, so `.create // empty` returned nothing for
# every level whose value was `false` -- which is precisely the value this gate
# tests for. Every comparison silently failed to match. `has()` + `tostring`
# distinguishes "absent" from "present and false".
# AN ABSENT LEVEL READS `false`, NOT EMPTY -- because that is what the gate it
# mirrors does. validation.tf wraps every one of these reads in
# `try(..., false)`, so a level missing from the map is treated as
# not-created / not-deleted. Returning "" here made an absent level match
# NEITHER arm, so the mirror and the gate disagreed on the one input shape the
# mirror's own fixtures use (they carry 2 keys, not all 7).
q() { printf '%s' "$JSON" | jq -r --arg k "$1" --arg f "$2" \
        'if has($k) and (.[$k] | has($f)) and (.[$k][$f] != null) then (.[$k][$f] | tostring) else "false" end' 2>/dev/null; }

for c in $(printf '%s' "$JSON" | jq -r 'to_entries[] | select(.value.intent == "conflict") | .key' 2>/dev/null); do
  REFUSALS="${REFUSALS}
  - ${c}: DL-16 CONFLICT (create AND delete both true)"
done

EDGES="$(printf '%s' "$REQ" | jq -r 'to_entries[] | .key as $d | .value[] | "\($d):\(.)"' 2>/dev/null)"
if [ -z "$EDGES" ]; then
  echo "retain: FAILED — the dependency graph came back empty; refusing to act on it." >&2
  exit 1
fi

for edge in $EDGES; do
  dep="${edge%%:*}"; req="${edge##*:}"
  if [ "$(q "$dep" delete)" = "false" ] && [ "$(q "$req" delete)" = "true" ]; then
    REFUSALS="${REFUSALS}
  - ${dep} is live while ${req} is being destroyed (O-02 orphan gate)"
  fi
  if [ "$(q "$dep" create)" = "true" ] && [ "$(q "$req" create)" = "false" ]; then
    REFUSALS="${REFUSALS}
  - ${dep} is being created while ${req} will not be (O-03 absent-requirements gate)"
  fi
done

if [ -n "$REFUSALS" ]; then
  echo "retain: FAILED — this is a config \`terraform plan\` would REJECT:" >&2
  printf '%s\n' "$REFUSALS" >&2
  echo "  Nothing has been removed from state. Fix the config, then re-run." >&2
  exit 1
fi

LEVELS="$(printf '%s' "$JSON" | jq -r 'to_entries[] | select(.value.intent == "retain") | .key' 2>/dev/null)"
if [ $? -ne 0 ]; then
  echo "retain: FAILED — could not parse the resolved intents as JSON." >&2
  exit 1
fi

# STATE IS READ ONLY TO DECIDE WHAT IS ALREADY GONE, and "cannot tell" is kept
# DISTINCT from "nothing to do". An earlier version carried a comment claiming
# it was "deliberately NOT fail-open" while doing exactly that: the else branch
# fires only when `state list` ERRORS, yet it printed "no state" and exited 0
# with stderr discarded. A transient backend error or lock contention therefore
# read as success -- the same silent shape as the grep bug this script already
# shipped once.
STATE=""
STATE_ERR="$WORK_ERR"
if STATE="$("$IAC" state list 2>"$STATE_ERR")"; then
  :
else
  # `[ ! -s "$STATE_ERR" ]` USED TO BE PART OF THIS TEST, and it was the last
  # fail-open hole: a `state list` that failed with EMPTY stderr -- SIGKILL, OOM,
  # a wrapper swallowing stderr -- was reported as "no state" and exited 0. That
  # is CLAUDE.md's CANNOT-TELL state dressed as success, which is the precise
  # shape this script has now shipped twice. A non-zero rc with nothing to
  # explain it is the LEAST trustworthy outcome, so it now fails loudly.
  if grep -qiE "no state file was found|state file.*not found|empty state" "$STATE_ERR" 2>/dev/null; then
    echo "retain: no state (nothing is managed yet) — nothing to retain."
    exit 0
  fi
  echo "retain: FAILED — could not read state, so it is unknown what is managed." >&2
  sed 's/^/  /' "$STATE_ERR" >&2
  exit 1
fi

if [ -z "$LEVELS" ]; then
  echo "retain: no level resolves to the retain intent — nothing to do."
  exit 0
fi

echo "retain: levels resolving to RETAIN (create:false, delete:false):"
for lvl in $LEVELS; do echo "  - $lvl"; done

RC=0
for lvl in $LEVELS; do
  # DERIVED FROM STATE, not assumed. The grep accepts both `module.<lvl>[0].…`
  # and an unindexed `module.<lvl>.…`, so hardcoding `[0]` could name an address
  # that does not exist -- measured: Terraform answers
  # `Error: Invalid target address / No matching objects found`, rc 1. Loud
  # rather than silent, and unreachable while all 7 modules use `count`, but the
  # mismatch was gratuitous.
  ADDR="$(printf '%s\n' "$STATE" | grep -oE "^module\\.${lvl}(\\[[^]]*\\])?" | head -1)"
  # ANCHORED, AND INDEX-AWARE. A count-driven module prints
  # `module.bastion[0].<type>.<name>` -- MEASURED against real Terraform. The
  # previous fixed-string `grep -qF "module.bastion."` could therefore NEVER
  # match, so every level was reported "not in state, skipping", the script
  # exited 0 having forgotten nothing, and the next `task up` DESTROYED the
  # level: the exact inverse of retain. The suite missed it because the stub
  # emitted UNINDEXED addresses that real Terraform never produces for a
  # `count` module -- a fixture that was not distinct on the axis under test.
  if ! printf '%s\n' "$STATE" | grep -qE "^module\.${lvl}(\[|\.)"; then
    echo "retain: $lvl — not in state, skipping (already forgotten)."
    continue
  fi
  if [ "$DRY_RUN" -eq 1 ]; then
    echo "retain: [dry-run] would run: $IAC state rm '$ADDR'"
    continue
  fi
  echo "retain: forgetting $ADDR (resources stay in Azure)"
  if ! "$IAC" state rm "$ADDR"; then
    echo "retain: FAILED — could not remove $ADDR from state." >&2
    RC=1
  fi
done

if [ "$RC" -ne 0 ]; then
  echo "retain: FAILED — one or more levels could not be removed from state." >&2
  exit 1
fi

if [ "$DRY_RUN" -eq 1 ]; then
  echo "retain: dry-run only — no state was modified."
else
  echo "retain: done. Those resources are no longer managed, and stay in Azure."
  echo "  While the level keeps create:false it plans nothing (count 0). If you"
  echo "  later set create:true, Terraform will try to CREATE them again and"
  echo "  collide with what is already there -- import them first."
fi
