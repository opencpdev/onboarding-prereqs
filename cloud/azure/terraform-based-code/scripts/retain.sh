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
# should gate this the way `up` is gated. That was deferred to O-06, which
# has NOW SHIPPED and did NOT add a prompt here -- so this is no longer a
# pending deferral but an open question nobody owns. (Left as a pointer
# rather than silently deleted: a deferral to a CLOSED item is a dangling
# claim, which is the class O-06 round 5 found in four places.)
# I REWROTE THE FIRST HALF OF THIS PARAGRAPH AND LEFT THE SECOND HALF SAYING
# THE OPPOSITE (round-6 F9): it still read "It is recorded there rather than
# half-built here. Until then ..." -- but it is NOT recorded in O-06 (grep the
# row: no retain-prompt question appears anywhere in it), and "until then" had
# lost its antecedent the moment the deferral stopped existing. That is the
# same half-sweep R-30 warns about, committed while fixing an instance of it.
# FILED AT LAST, as R-47 in `reviewer-agent-first-synthesis-items-tracker.md`
# (O-06 round 10). It stayed un-owned for four epics BECAUSE it lived only
# here: a question in a code comment is invisible to every tracker scan, so
# nothing could ever surface it for a decision. `--dry-run` remains the
# preview and the honest description of what this script does.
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

# ROUND-7b F9: `mktemp`'s result was unchecked. Reproduced with
# TMPDIR=/nonexistent: the script ran on with an EMPTY $WORK_ERR and produced
# `retain.sh: line 285: : No such file or directory`, `sed: can't read :`, and
# then the MISLEADING "could not read state, so it is unknown what is managed" —
# rc 1 with nothing removed, so it failed CLOSED, but it blamed the wrong thing.
# That signature (rc 1, empty RM_LOG, no gate message) is also the best candidate
# explanation for the never-explained one-off CASE 1 in tests/test_o03_retain.sh
# failure: round 7b hit it exactly once in 16384 runs, during
# disk exhaustion. Fail on the real cause, and say so.
WORK_ERR="$(mktemp "${TMPDIR:-/tmp}/retain-stderr.XXXXXX" 2>/dev/null)" || WORK_ERR=""
if [ -z "$WORK_ERR" ] || [ ! -w "$WORK_ERR" ]; then
  echo "retain: FAILED — could not create a temporary file in \"${TMPDIR:-/tmp}\"." >&2
  echo "  nothing has been read or removed. check that the directory exists, is" >&2
  echo "  writable, and that the filesystem is not full, then re-run." >&2
  exit 1
fi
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

# REFUSE ON THE FOUR DL-16 LIFECYCLE GATES -- NOT on "any config the plan would
# reject", which is what this comment and the operator guide both claimed for two
# rounds. MEASURED with real Terraform: `terraform plan` on
# tests/data/bad-cidr-overlap.yaml fails with `Resource precondition failed`,
# while `retain.sh --dry-run` on the same input passes every gate here and exits
# 0. There are 39 preconditions in validation.tf; this mirrors the FOUR in the
# `O-02: DL-16 lifecycle gates` block -- conflict, absent-requirements,
# unknown-levels and orphan -- because those are the ones about
# LIFECYCLE INTENT, which is what this script acts on. The rest are shape and
# coherence rules that a state-forget does not touch.
# The honest guarantee is: this script will not forget a level out of state on a
# config whose LIFECYCLE INTENTS are illegal. It is not a substitute for `task
# plan`, and the guide now says so in those words.
#
# `terraform console` evaluates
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
# All four gates are MIRRORED here from the same resolved map AND the same
# dependency graph the preconditions read, so the two cannot disagree about
# either intent or edges. It is still a mirror of the RULES, not the gate: a NEW
# KIND of precondition in validation.tf will not appear here automatically.
# Known coupling, and why the guide states the rationale rather than enumerating
# gates. What is no longer possible is the edge-set drift that shipped once.
REFUSALS=""
# AN ABSENT LEVEL READS "" -- DISTINGUISHABLE FROM "false" -- and that is
# load-bearing, not laziness. Round 4 changed this to return "false" on the
# reasoning that validation.tf wraps every read in `try(..., false)`. That is
# true but does NOT imply one default here, because the four sides of the two
# gates want DIFFERENT answers for an absent level:
#
#   orphan   dep: try(_lifecycle_live_dependents[dep], false) -> absent = NOT live -> no fire
#   orphan   req: try(resolved[req].delete,            false) -> absent = not deleting -> no fire
#   absent   dep: try(resolved[dep].create,            false) -> absent = not creating -> no fire
#   absent   req: !try(resolved[req].create,           false) -> absent = !false = TRUE -> FIRES
#
# Three sides must read "no fire" and the fourth must read "fire". A single
# default cannot express that: returning "false" made the orphan DEP side read
# an absent level as LIVE and refuse (a false refusal); returning "" alone made
# the absent-requirements REQ side permit (a false permit). So the default is ""
# and the REQUIRED test below is `!= "true"`, which fires on absent AND on
# present-but-false -- exactly what `!try(..., false)` does.
#
# Round 4's justification for "false" ("the mirror's fixtures carry 2 keys") was
# invalidated inside its own commit, which made every fixture carry all 7; the
# branch was dead in every case and mutating it back left the suite at 28/28.
#
# ROUND-7a F4 — THE CORRECTION ABOVE WAS ITSELF UNSUPPORTED, so here is the
# measured position rather than a third story. BOTH mutants SURVIVE the suite at
# 31/31: `else ""` -> `else "false"`, and `!= "true"` -> `= "false"`. The round-6
# comment claimed "CASE 18 in tests/test_o03_retain.sh pins the other side" —
# it does not; CASE 18 in tests/test_o03_retain.sh pins the UNKNOWN-LEVELS gate
# (neutralising that gate fails CASE 17 in tests/test_o03_retain.sh,
# CASE 18 in tests/test_o03_retain.sh and CASE 18b in tests/test_o03_retain.sh
# -- a separate, real proof).
#
# THE HONEST STATUS IS: UNREACHABLE BY CONSTRUCTION, not "tested".
#   - `lifecycle_resolved[*].create/delete` come from `coalesce(...)`, which
#     cannot return null, so "PRESENT with a null value" never arrives from a
#     real `terraform console`.
#   - an absent level DOES reach these comparisons -- the unknown-levels check is
#     inside the same `for edge` loop and only APPENDS to $REFUSALS, with no
#     `continue`, so `q` is still called on that iteration. What it cannot do is
#     change the OUTCOME: $REFUSALS is already non-empty, so the script refuses
#     on either default. (Round-8 F7: the previous wording said "cannot reach
#     these comparisons at all", which was simply wrong about the control flow.
#     The conclusion held; the stated reason did not. A wrong "unreachable"
#     claim is worse than a missing test, because it closes the question.)
# So the default and the `!= "true"` form are both defensive residue. They are
# KEPT because `!= "true"` is the exact reading of `!try(..., false)` and firing
# is the safe direction on a malformed payload — not because a test proves them.
# Recorded this way so the next reader does not mistake defensive code for
# covered code.

# `//` IS NOT A DEFAULT-IF-MISSING OPERATOR. jq's alternative operator treats
# BOTH null and **false** as empty, so `.create // empty` returned nothing for
# every level whose value was `false` -- precisely the value these gates test.
q() { printf '%s' "$JSON" | jq -r --arg k "$1" --arg f "$2" \
        'if has($k) and (.[$k] | has($f)) and (.[$k][$f] != null) then (.[$k][$f] | tostring) else "" end' 2>/dev/null; }

for c in $(printf '%s' "$JSON" | jq -r 'to_entries[] | select(.value.intent == "conflict") | .key' 2>/dev/null); do
  REFUSALS="${REFUSALS}
  - ${c}: DL-16 CONFLICT (create AND delete both true)"
done

EDGES="$(printf '%s' "$REQ" | jq -r 'to_entries[] | .key as $d | .value[] | "\($d):\(.)"' 2>/dev/null)"
if [ -z "$EDGES" ]; then
  echo "retain: FAILED — the dependency graph came back empty; refusing to act on it." >&2
  exit 1
fi

# GATE 2 OF 4 -- UNKNOWN LEVELS, and this one shipped UNMIRRORED. `validation.tf`'s
# DL-16 block holds FOUR preconditions, not three: conflict, absent-requirements,
# **unknown-levels** and orphaned-dependents. `terraform console` does NOT run
# preconditions, so a `requires` naming a level that `lifecycle.tf` does not
# resolve reaches this script -- and the previous CASE 18 in tests/test_o03_retain.sh
# asserted it must PROCEED to `state rm`, i.e. pinned fail-OPEN on a config `terraform plan`
# REJECTS. That is the exact shape this script has now shipped three times, so it
# fails CLOSED: a graph naming a level the resolver does not know is a corrupt
# payload, and "I cannot tell" must never mean "go ahead".
for edge in $EDGES; do
  dep="${edge%%:*}"; req="${edge##*:}"
  for side in "$dep" "$req"; do
    if ! printf '%s' "$JSON" | jq -e --arg k "$side" 'has($k)' >/dev/null 2>&1; then
      REFUSALS="${REFUSALS}
  - the dependency graph names ${side}, which the resolved intents do not contain (unknown-levels gate)"
    fi
  done
  if [ "$(q "$dep" delete)" = "false" ] && [ "$(q "$req" delete)" = "true" ]; then
    REFUSALS="${REFUSALS}
  - ${dep} is live while ${req} is being destroyed (O-02 orphan gate)"
  fi
  # `!= "true"`, NOT `= "false"`: mirrors `!try(resolved[req].create, false)`,
  # which is TRUE both when the level says create:false and when it is ABSENT.
  if [ "$(q "$dep" create)" = "true" ] && [ "$(q "$req" create)" != "true" ]; then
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
