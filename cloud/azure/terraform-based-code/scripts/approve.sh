#!/usr/bin/env bash
# =============================================================================
# scripts/approve.sh — the per-item review gate (O-04, PRD §10 U6 / DL-17).
#
# WHAT THIS FILE OWNS. THREE Tracker rows built it:
#   O-04 — `terraform show -json tfplan` -> per-item rows (action/address/
#          diff). Acceptance "rows rendered; JSON-driven (resource-agnostic)".
#   O-05 — the `y`/`n`/`a`/`q` per-item walk and `--partial` via `-target`.
#   O-06 — the U7 no-op below (`humanInteraction: false` => exit 0), which is
#          what makes `task approve` safe to run unconditionally in CI.
#
# STILL NOT HERE: U8's elevated destroy confirmation and the CI destroy-guard.
# They live in `scripts/up.sh` (M-07) and run BEFORE it delegates here, so the
# rule has one home. See the --partial block near the end for the single place
# that distinction bites.
#
# THIS BLOCK HAS NOW GONE STALE THREE TIMES, ON THE SAME MECHANISM. It said
# "O-05 ... NOT implemented here" until O-05 shipped the walk; it said "it does
# not pretend to be U6" after it did; and it listed O-06's routing under "still
# not here" while that routing sat 70 lines below. Each time the sentence
# describing a DEFERRAL became a lie the moment the deferral landed, and
# nothing greps for that. CASE 14 in tests/test_n09_guide.sh now checks the
# guide for this shape; THIS file is still on the author.
#
# WHY IT ASKS AT ALL, which predates the walk. `scripts/up.sh` delegates here
# THE MOMENT THIS FILE EXISTS and treats exit 0 as "approved". If this only
# rendered and exited 0, creating it would have DELETED U1's whole-plan gate:
# `task up` would print a table and then apply without asking anybody. The
# file's mere existence would have made the repo less safe. O-04 therefore
# shipped U1's coarse confirmation as a placeholder; O-05 replaced it with the
# per-item walk PRD U6 specifies.
#
# IT ALSO INHERITS U7'S TTY GATE, and that was learned the hard way: `up.sh`
# delegates here BEFORE its own `[ ! -t 0 ]` check, so the first version of this
# file made `yes | task up` apply unattended where it had previously FAILED.
# The claim "does not drop a gate on the way to becoming U6" was in this header
# while the gate was being dropped. Whatever else changes, the tty test below
# must stay, or creating a finer gate keeps removing a coarser one.
#
# ALL-OR-NOTHING IS THE DEFAULT, not a shortcut, and since O-05 it is the
# DEFAULT rather than the only behaviour. `terraform apply <planfile>` cannot
# apply part of a saved plan, and PRD R-9 chose that deliberately: "default to
# review-all-then-apply the saved `tfplan` atomically", with `-target`
# reserved for an advanced `--partial` mode because Terraform flags targeting
# as exceptional. So a rejection here aborts the whole apply UNLESS --partial
# was asked for explicitly; that is the intended semantics, not a limitation.
#
# JSON-DRIVEN, WHICH IS THE POINT OF THE ROW. Every row is derived from
# `resource_changes[]` — nothing switches on resource TYPE anywhere below, so a
# provider or resource this repo has never heard of renders correctly with no
# change here. PRD U6: "new resource types need no wrapper change".
#
# FAILS CLOSED, EVERY TIME ONCE PAST THE U7 NO-OP.
# (The scope matters and was missing: with humanInteraction:false this exits 0
# with NO plan file at all, because the no-op is checked before the plan is
# read — deliberately, so CI can run plan->approve->up unconditionally. The
# sentence below asserted the opposite three lines above the branch that
# falsifies it.) A plan it cannot read, a document that is not a
# plan, junk on stdout, a missing file, or no way to ask the operator all exit
# non-zero. "I cannot tell" must never reach `up.sh` as "approved" — that is
# the same rule `up.sh` enforces for a plan it cannot read, and the same one
# `retain.sh` had to be taught four times.
# =============================================================================
set -uo pipefail

# TWO SHELL-ONLY HELPERS, so that rendering the plan depends on no external
# binary beyond `jq` (whose absence IS checked, and fails closed). Round-4 F1
# and F5 were both "a missing coreutils tool silently degraded the gate":
# `head`/`tail` turned an unreadable count into an approval, and `sed` dropped
# the rows while still prompting.
NL=$'\n'
indent() { while IFS= read -r __l; do printf '  %s\n' "$__l"; done; }

# ARGUMENTS: an optional --partial anywhere, then the plan file.
# --partial IS THE EXCEPTIONAL PATH (PRD R-9), so it is opt-in per invocation
# and never inferred.
PARTIAL=0
PLAN_ARG=""
for __a in "$@"; do
  case "$__a" in
    --partial) PARTIAL=1 ;;
    -*)        echo "approve: FAILED — unknown option \"$__a\"." >&2; exit 1 ;;
    *)         [ -z "$PLAN_ARG" ] && PLAN_ARG="$__a" ;;
  esac
done
# PLAN_OUT IS HONOURED (round-1 F4). The Taskfile's `approve` description
# promised "override ... the plan with PLAN_OUT" and nothing here read it, so
# `PLAN_OUT=plans/prod.tfplan task approve` reviewed `tfplan` -- a DIFFERENT,
# possibly stale plan from the one `task up` would apply, with no warning.
# A positional argument still wins, so `approve.sh some.tfplan` is unchanged.
# PRECEDENCE: positional > PLAN_OUT > tfplan. NOT PROVEN, AND SAID SO
# (round-3 F9): inverting the two tiers survives every suite, because
# `scripts/up.sh` passes "$PLAN_OUT" POSITIONALLY, so on the shipped path the
# two always agree and the mutant is equivalent. It matters only to someone
# invoking this script directly with both set. Recorded as a documented
# intention rather than a tested guarantee. It was written as
# `${PLAN_FILE:-${PLAN_OUT:-tfplan}}` with the loop assigning PLAN_FILE, so the
# `PLAN_FILE` tier was DEAD -- the loop blanked it first, and an operator
# setting PLAN_FILE in the environment silently got `tfplan`. Renaming the loop
# variable makes the three real tiers visible instead of implying four.
PLAN_FILE="${PLAN_ARG:-${PLAN_OUT:-tfplan}}"

# THE TARGETS FILE IS CLEARED BEFORE ANY PATH THAT CAN EXIT **ZERO**.
# Not "before anything can exit", which is what this said and which the
# unknown-option branch above falsifies -- `approve.sh --bogus` exits 1 with a
# stale targets file still on disk. That is harmless today (a non-zero exit
# makes up.sh abort, and up.sh only reads the file on the HUMAN=true path), but
# the claim was load-bearing and wrong. What matters is that no path returns
# SUCCESS with a previous run'"'"'s selection still readable. `up.sh` reads it to
# decide between an atomic apply and a targeted one, so a file left behind by
# an EARLIER run would make this run apply the PREVIOUS run's selection. It is
# removed here rather than on the write path because several paths exit 0
# without ever reaching the walk.
TARGETS_FILE="${PLAN_FILE}.targets"
rm -f "$TARGETS_FILE" 2>/dev/null
if [ -e "$TARGETS_FILE" ]; then
  echo "approve: FAILED — a stale $TARGETS_FILE could not be removed." >&2
  echo "  up.sh would read it and apply the PREVIOUS run's selection." >&2
  exit 1
fi

# ---- U7 ROUTING (Tracker O-06, PRD.md:325 "no-op when humanInteraction:false")
# `task approve` is a pipeline step: CI runs plan -> approve -> up
# unconditionally, so with humanInteraction:false this must simply step aside
# and succeed. It is checked HERE, before the plan is read and before the tty
# gate, for two reasons: a CI runner has no terminal, so if the tty refusal won
# the race the task would fail every CI run; and a true no-op should not depend
# on a plan file existing.
#
# THE DEFAULT DIRECTION IS THE WHOLE SAFETY ARGUMENT. The no-op exits 0, and
# `scripts/up.sh` reads exit 0 from this script as "approved". So an unreadable
# config -- no yq, no input file, a value that is neither true nor false --
# must behave like humanInteraction:TRUE and prompt. Defaulting the other way
# would turn a typo in input.yaml, or a missing yq, into a silent apply. That
# is why the default below is `true` and why there is no branch that treats
# "cannot tell" as "skip the gate".
INPUT="${INPUT:-inputs/input.example.yaml}"
__human() {
  local v=""
  # EQUIVALENT MUTANT, RECORDED NOT COUNTED (R-30). Replacing this guard with
  # `if true` leaves every suite green, and that is correct rather than a gap:
  # without yq the command substitution fails, with an unreadable $INPUT yq
  # errors, and both land on v="" -> the `true` default -> prompt. The guard
  # buys clarity and one less subprocess, not behaviour. The DEFAULT is what
  # carries the safety here, and that IS pinned -- flipping it to `false`
  # fails 93 assertions (derived:
  # 62 o04 + 25 o05 + 6 o06; re-derive, do not copy. It read 91 until O-06
  # round 2 — the figure was taken before later cases widened the surface,
  # which is precisely why R-30 says a number must be derived at the time it
  # is written, not carried forward).
  if command -v yq >/dev/null 2>&1 && [ -r "$INPUT" ]; then
    v="$(yq -r '.execution.humanInteraction' "$INPUT" 2>/dev/null)" || v=""
  fi
  case "$v" in
    true|false) printf '%s' "$v" ;;
    *)          printf 'true' ;;   # cannot tell => ASK. Never skip the gate.
  esac
}
if [ "$(__human)" = "false" ]; then
  echo "approve: execution.humanInteraction=false — nothing to approve here (U7)."
  echo "  per-item approval is skipped deliberately and auditably in the config;"
  echo "  scripts/up.sh applies the saved plan non-interactively. ($INPUT)"
  exit 0
fi

# ---- the IaC binary ---------------------------------------------------------
IAC=""
if command -v terraform >/dev/null 2>&1; then IAC="terraform"
elif command -v tofu >/dev/null 2>&1; then IAC="tofu"
else
  echo "approve: FAILED — neither terraform nor tofu is on PATH." >&2
  exit 1
fi

if ! command -v jq >/dev/null 2>&1; then
  echo "approve: FAILED — jq is required to read the plan JSON." >&2
  exit 1
fi

if [ ! -f "$PLAN_FILE" ]; then
  echo "approve: FAILED — no saved plan at \"$PLAN_FILE\"." >&2
  echo "  run: task plan    (M-06 writes it; this reviews exactly that file)" >&2
  exit 1
fi

# ---- read the plan ----------------------------------------------------------
# STDERR IS NOT REDIRECTED (round-4 F4). It was `2>/dev/null`, so a failing
# `show` -- a state snapshot from a newer Terraform, a corrupt plan file --
# printed only "exited 1" with the cause discarded. `scripts/up.sh` makes the
# identical call under its "stderr is NOT captured and NOT redirected" note. Only STDOUT is captured, so terraform's
# diagnostics flow to the operator's terminal untouched.
SHOW_JSON="$("$IAC" show -json "$PLAN_FILE")"; SHOW_RC=$?
if [ "$SHOW_RC" -ne 0 ] || [ -z "$SHOW_JSON" ]; then
  echo "approve: FAILED — '$IAC show -json $PLAN_FILE' exited $SHOW_RC." >&2
  exit 1
fi

# THE DOCUMENT MUST ACTUALLY BE A PLAN. `format_version` is the marker every
# `show -json` emits; `resource_changes` may be ABSENT when there are no
# changes (terraform tags it `omitempty`), so its absence is valid and only a
# WRONG SHAPE is rejected. Copied in spirit from up.sh's guard, which learned
# this the hard way: a check that merely asks `has("resource_changes")` passes
# for a string, a number or null.
if ! printf '%s' "$SHOW_JSON" | jq -e '
      (type == "object")
      and has("format_version")
      and (if (has("resource_changes") | not) then true
           else (.resource_changes | type == "array")
                and all(.resource_changes[];
                          (.change.actions | type) == "array")
           end)' >/dev/null 2>&1; then
  echo "approve: FAILED — that is not a plan document I can read." >&2
  echo "  expected format_version, and resource_changes (if present) an array" >&2
  echo "  of changes each with an actions array. Nothing has been approved." >&2
  exit 1
fi


# ---- build the rows ---------------------------------------------------------
# ACTION LABELS come from the actions ARRAY, never from the resource type.
# A REPLACE is `["delete","create"]` (or the create-before-destroy ordering,
# `["create","delete"]`) and must read as ONE replace row — up.sh's header
# records why: a check that looked for a lone "delete" let a cluster be
# destroyed and rebuilt with no gate, and DL-6 makes that the common case.
#
# `no-op` entries are DROPPED — EXCEPT when they carry `importing` or
# `previous_address`, which are real, operator-visible changes wearing a no-op
# action. MEASURED against real `terraform plan -out` runs: an import emits
# `{"actions":["no-op"],"importing":{"id":...}}` while the CLI prints
# "1 to import", and a `moved` block emits
# `{"actions":["no-op"],"previous_address":...}` while the CLI prints
# "has moved to". Dropping those made every-entry-is-one plans render EMPTY, so
# this script said "the plan changes nothing" and EXITED 0 — `up.sh` would then
# apply an import or a move unreviewed. An earlier version of this comment said
# "terraform's own plan output omits them", which is FALSE for exactly these two
# and is why the hole existed. They are labelled `import` / `move`.
# A pure no-op is still dropped: an approval list padded with resources nobody
# is touching teaches the operator to skim, which is the failure this gate
# exists to prevent.
#
# THE DIFF NAMES THE ATTRIBUTES THAT CHANGED, comparing before against after
# key by key. It is a summary, not a full diff: the point is to tell the
# operator WHAT MOVED so they know whether to look closer, and a full value
# dump would bury that. Both sides default to {} so a create (before: null) and
# a delete (after: null) both work without a special case.
#
# `after_unknown` IS CONSULTED, and must be. Terraform OMITS not-yet-known
# attributes from `after` entirely and lists them in `after_unknown`, so a key
# comparison alone never sees them. MEASURED: an in-place update whose only
# changing attributes are computed rendered as `update  <addr>  -` — an action
# with nothing named, which is precisely the operator-facing failure this gate
# exists to prevent, and the common shape in this repo (AKS attributes derived
# from UAMI ids, FQDNs and subnet ids). Those keys are marked `name(unknown)`
# so the operator can tell "this will change, value not yet known" from a
# concrete before/after move.
# THE COUNT COMES FROM jq, NOT FROM `grep -c`. Counting lines assumes one row
# is one line, which is exactly the assumption a control character in an address
# breaks. jq emits the count on the first line and the rows after it, so the two
# can never disagree even if sanitising ever misses a shape.
ROWS_AND_COUNT="$(printf '%s' "$SHOW_JSON" | jq -r '
  [ (.resource_changes // [])[]
  | (.change.actions // []) as $a
  | select($a != ["no-op"]
           or (.change.importing? != null)
           or (.previous_address? != null))
  | (if   ($a == []) then "?"
     elif (.change.importing? != null) and ($a == ["no-op"]) then "import"
     elif (.change.importing? != null) and (($a | index("delete")) != null) and (($a | index("create")) != null) then "import+replace"
     elif (.change.importing? != null) then "import+\($a | join("+"))"
     elif (.previous_address? != null) and ($a == ["no-op"]) then "move"
     elif (.previous_address? != null) then "move+\($a | join("+"))"
     elif (($a | index("delete")) != null) and (($a | index("create")) != null) then "replace"
     elif $a == ["create"] then "create"
     elif $a == ["update"] then "update"
     elif $a == ["delete"] then "delete"
     elif $a == ["read"]   then "read"
     else ($a | join("+")) end) as $act_raw
    # THE ACTION LABEL IS SANITISED TOO (round-5 F5). THE THIRD AND LAST column
    # of this family. CASE 28 in tests/test_o04_approve.sh closed ADDRESS and the
    # comment declared the family closed; CASE 36 in tests/test_o04_approve.sh
    # closed the ATTRIBUTE NAME and declared it closed again.
    # Both claims were false: `join("+")` over `.change.actions` was never
    # sanitised, so actions ["cre\nate"] rendered "2 item(s)" over THREE table
    # body lines with ADDRESS and CHANGED shifted onto the continuation. As
    # unreachable from a real provider as the other two, and fixed for the same
    # reason -- a half-closed family described as closed is the exact claim this
    # repo keeps catching, and declaring it closed twice while it was open is
    # worse than never having claimed it. CASE 42 in tests/test_o04_approve.sh
    # pins it by counting table body lines, exactly as
    # CASE 36 in tests/test_o04_approve.sh does for the attribute-name column.
    | ($act_raw | gsub("[[:cntrl:]]"; " ")) as $act
  | ((.change.before // {}) | if type == "object" then . else {} end) as $b
  | ((.change.after  // {}) | if type == "object" then . else {} end) as $af
  | ((.change.after_unknown // {}) | if type == "object" then . else {} end) as $au
  | ([ $au | to_entries[] | select(any(.value | ..; . == true)) | .key ]) as $unk
  | ((($b | keys_unsorted) + ($af | keys_unsorted) + $unk) | unique) as $ks
  | ([ $ks[] as $k
       | ($k | gsub("[[:cntrl:]]"; " ")) as $sk
       | if ($unk | index($k)) != null then "\($sk)(unknown)"
         elif ($b[$k]?) != ($af[$k]?) then $sk
         else empty end ] | join(", ")) as $diff
  # ADDRESS IS SANITISED, not trusted — EVERY control character, not just TAB.
  # A NEWLINE in a `for_each` key split the row in two AND inflated the item
  # count: measured, two resource changes rendered as "3 item(s)" with the
  # CHANGED column appearing under ADDRESS on the continuation line. A CR
  # overprints the address on a terminal. `scripts/up.sh` already settled this
  # family once — its DESTROYS note requires "string, non-empty, free of
  # CONTROL CHARACTERS" after a measured newline bypass made its count and its
  # names disagree — and this is the same defect in the same shape. The first
  # version here patched TAB alone, which is fixing one member of a family the
  # repo had already closed.
  # THE DIFF KEYS ARE SANITISED TOO (round-3 F10). The first fix closed this
  # family for the ADDRESS column only, and the comment then claimed the family
  # was closed — measured, a control character in an ATTRIBUTE NAME still split
  # the table one column over. Attribute names are identifiers in every real
  # provider schema, so this is defence rather than a reachable defect, but a
  # half-closed family described as closed is the claim this repo keeps
  # catching -- and it was claimed here TWICE while the ACTION column was still
  # open (round-5 F5). All THREE columns are sanitised now: action, address and
  # diff keys.
  # A TAB in an address — legal in a
  # `for_each` key — would split the row into an extra `column -t` cell and
  # shift CHANGED under the wrong heading, so the operator reads the wrong
  # thing. A missing address renders the literal "null" through interpolation,
  # so it is named explicitly instead. (This comment first carried an
  # APOSTROPHE, which closed the single-quoted jq program and handed the rest
  # of it to bash -- the same hazard as an unescaped backtick, caught by
  # `bash -n`.) Neither is produced by terraform today;
  # both are cheap to make impossible rather than to rely on.
  | ((.address // "(no address)") | gsub("[[:cntrl:]]"; " ")) as $addr
  | "\($act)\t\($addr)\t\(if $diff == "" then "-" else $diff end)"
  ] | "\(length)", .[]
')"
ROWS_RC=$?
# THE RENDERER'S EXIT STATUS IS CHECKED, and this was a real fail-open
# (round-3 F1). `jq` can fail on a document the shape validator ACCEPTS — it
# deliberately does not constrain `.address`'s TYPE — and an unchecked failure
# left `$ROWS_AND_COUNT` empty, which this script then read as "the plan changes
# nothing" and exited 0. MEASURED at a terminal on a plan containing a DELETE:
# jq errored, the script announced "changes nothing", and returned 0, which
# `up.sh` treats as APPROVED. The header two screens up claims "FAILS CLOSED,
# EVERY TIME"; it did not. The same trigger exists for any `jq` built without
# regex support, since only `command -v jq` is checked — that would turn EVERY
# real plan into a silent approval.
# This is the `SHOW_RC` guard one stage later: that one was added for `show`,
# and the renderer was left unguarded.
if [ "$ROWS_RC" -ne 0 ]; then
  echo "approve: FAILED — could not render the plan rows (jq exited $ROWS_RC)." >&2
  echo "  the plan was READ but not understood, so nothing is approved. This is" >&2
  echo "  never 'no changes': an unreadable plan and an empty one are different" >&2
  echo "  answers and only one of them is safe." >&2
  exit 1
fi
# SPLIT WITHOUT `head`/`tail`, AND VALIDATE THE COUNT (round-4 F1). This was
# the `ROWS_RC` fail-open one stage later, and it is the same lesson a third
# time: the split was `head -1` / `tail -n +2`, NEITHER pipeline's status was
# checked, `${ROW_COUNT:-0}` defaulted an unreadable count to THE PERMISSIVE
# VALUE, and `2>/dev/null` threw the evidence away. MEASURED at a terminal with
# `head` withheld: a REPLACE of the cluster printed "the plan changes nothing",
# printed the replace row anyway, asked nothing, and exited 0 -- which up.sh
# reads as APPROVED. With `tail` withheld a create-only plan rendered an EMPTY
# table and did the same, and up.sh's U8 does not fire on a create-only plan,
# so that apply had ZERO gates. The header's "FAILS CLOSED, EVERY TIME" was
# false on both paths.
# Parameter expansion removes the dependency rather than checking it -- up.sh
# deliberately dropped its own `head` dependency for this reason, and this
# script had reintroduced BOTH. The `case` is load-bearing: `${VAR#*$'\n'}`
# returns THE WHOLE STRING when there is no newline, which is exactly the
# zero-change plan, so the naive rewrite renders the count "0" as a row
# (CASE 39b pins it).
case "$ROWS_AND_COUNT" in
  *"$NL"*) ROW_COUNT="${ROWS_AND_COUNT%%"$NL"*}"; ROWS="${ROWS_AND_COUNT#*"$NL"}" ;;
  *)       ROW_COUNT="$ROWS_AND_COUNT";           ROWS="" ;;
esac
case "$ROW_COUNT" in
  ''|*[!0-9]*)
    echo "approve: FAILED — the row count is not a number ([$ROW_COUNT])." >&2
    echo "  the plan was READ but not understood, so nothing is approved." >&2
    exit 1 ;;
esac

if [ "$ROW_COUNT" -eq 0 ] || [ -z "$ROWS" ]; then
  # OUTPUT-ONLY PLANS ARE NOT "NOTHING" (review F9). A plan can carry
  # `output_changes` with no resource changes at all; terraform still applies
  # it, and the operator is entitled to know that rather than be told the plan
  # changes nothing. There is no resource to approve, so this still exits 0 —
  # but it says which it is.
  OUT_CHANGED="$(printf '%s' "$SHOW_JSON" | jq -r '
      [ (.output_changes // {}) | to_entries[]
        | select((.value.actions // ["no-op"]) != ["no-op"]) | .key ] | join(", ")
    ' 2>/dev/null)"
  if [ -n "$OUT_CHANGED" ]; then
    echo "approve: no resource changes; OUTPUT values change: $OUT_CHANGED"
    echo "  nothing to approve per-item — outputs are applied with the plan."
  else
    echo "approve: the plan changes nothing — nothing to approve."
  fi
  __NOTHING_TO_APPROVE=1
fi


COUNT="$ROW_COUNT"

# ---- render -----------------------------------------------------------------
# Tab-separated through `column -t`, matching scripts/report.sh. If `column` is
# missing the rows still print, tab-separated: an unaligned table the operator
# can read beats refusing to show them the plan.
# OUTPUT CHANGES ARE SHOWN WHENEVER THEY EXIST (round-2 F11). They were
# surfaced only on the zero-resource-row path, so a plan with BOTH applied
# output changes the operator never saw. They are not per-item approvable —
# terraform applies them with the plan — so they are reported, not rowed.
OUT_CHANGED_ALL="$(printf '%s' "$SHOW_JSON" | jq -r '
    [ (.output_changes // {}) | to_entries[]
      | select((.value.actions // ["no-op"]) != ["no-op"]) | .key ] | join(", ")
  ' 2>/dev/null)"

# "LISTING ... approval below is whole-plan U1" until O-05. That wording was
# accurate while this script held U1's placeholder; O-05 made it FALSE, and a
# header that understates the gate is as misleading as one that overstates it.
echo "approve: $COUNT item(s) in $PLAN_FILE (per-item review, U6):"
if [ -n "$OUT_CHANGED_ALL" ]; then
  echo "approve: OUTPUT values also change: $OUT_CHANGED_ALL"
fi
echo
# INDENTED WITHOUT `sed` (round-4 F5). `column`'s absence was handled and
# `sed`'s was not: withheld, the rows did not print at all and the script went
# on to ask "apply all 1 item(s)?" -- asking the operator to approve items they
# were never shown -- the exact invariant that
# CASE 12 in tests/test_o04_approve.sh exists to protect.
# Cosmetic indentation must not be able to swallow the plan.
if command -v column >/dev/null 2>&1; then
  { printf 'ACTION\tADDRESS\tCHANGED\n'; printf '%s\n' "$ROWS"; } | column -t -s $'\t' | indent
else
  { printf 'ACTION\tADDRESS\tCHANGED\n'; printf '%s\n' "$ROWS"; } | indent
fi
echo

# U7'S ROUTING — CHECKED BEFORE EVERY EXIT, and that placement is the fix,
# not a detail. Round 2 measured the first version still applying unattended:
# the empty/output-only branch `exit 0`s, and it sat ABOVE this test, so
# `yes | task up` on an empty or output-only plan approved with nobody asked —
# on the very path the output-only fix had just created. A gate that only
# guards the interesting branch is not a gate. Nothing below may exit 0 before
# this runs. It sits AFTER rendering on purpose: showing the rows costs
# nothing and the operator (or the log) should see WHAT was refused.
#
# U7'S ROUTING, WHICH THIS FILE BROKE AND NOW RESTORES. `up.sh` delegates here
# BEFORE its own `[ ! -t 0 ]` check, so once this file exists that check is
# unreachable and THIS script owns it. Without the test below, creating
# approve.sh silently changed `yes | task up` from "FAILED — stdin is not a
# terminal ... set execution.humanInteraction: false for CI (U7)" into an
# unattended APPLY. MEASURED both ways by review. The header of this file
# claimed it "does not drop a gate on the way to becoming U6" while doing
# exactly that; U7 says a non-interactive run must go through
# `humanInteraction: false`, not through a pipe that happens to contain "yes".
if [ ! -t 0 ]; then
  echo "approve: FAILED — stdin is not a terminal, so there is nobody to ask." >&2
  echo "  a pipe containing \"yes\" is NOT approval: U7 routes non-interactive" >&2
  echo "  runs through execution.humanInteraction: false, which skips this gate" >&2
  echo "  deliberately and is auditable in the config. Nothing approved." >&2
  exit 1
fi

if [ "${__NOTHING_TO_APPROVE:-0}" = "1" ]; then
  # Nothing to approve per-item, and the tty gate above has already run — so an
  # empty or output-only plan can no longer be the hole that lets a non-tty run
  # through (round-2 F2).
  exit 0
fi

# ---- the per-item gate (U6, Tracker O-05) -----------------------------------
# WHY THE ROWS WERE ALREADY PRINTED ABOVE AND ARE PRINTED AGAIN HERE: the table
# is the OVERVIEW -- the operator sees the whole plan before answering anything
# about any of it, which is the invariant CASE 12 in tests/test_o04_approve.sh
# protects. The walk then re-states each item as it asks, so the question is
# never about a row that scrolled off.
#
# U8 IS NOT RE-IMPLEMENTED HERE, DELIBERATELY. `scripts/up.sh` already runs the
# destroy guard BEFORE delegating to this script: a plan that destroys or
# replaces anything needs execution.confirmDestroy:true, or an elevated
# re-type of a destroyed address at a terminal, or it fails fast when nobody
# can be asked. That is the "CI fails on unguarded destroy" half of O-05's
# acceptance and it shipped at M-07 with tests/test_m07_up.sh covering it.
# Duplicating it here would ask the operator to confirm the same destroy twice
# and give two places for the rule to drift apart.
echo "approve: per-item review (U6). y=apply this one, n=skip it,"
echo "  a=apply this and all remaining, q=quit and apply nothing."
if [ "$PARTIAL" -eq 1 ]; then
  echo "approve: --partial is ON — skipped items will be EXCLUDED and the rest"
  echo "  applied with -target (PRD R-9: exceptional, logged)."
else
  echo "approve: --partial is off, so a single 'n' aborts the whole apply —"
  echo "  a saved plan is atomic and cannot be applied in part (PRD R-9)."
fi
echo

APPROVED=""
APPROVED_DESTRUCTIVE=""
APPROVE_ALL=0
REJECTED=0
IDX=0

# ROWS ARE READ ON FD 3, NOT STDIN. A `while read <<<"$ROWS"` loop owns stdin,
# so the `read` that asks the operator would consume the NEXT ROW as the
# answer instead of waiting for a keystroke -- every item after the first
# would be "answered" by its own table row, and a row beginning with "a" would
# approve the entire remaining plan. Keeping stdin on the terminal is the
# whole reason for the 3<<< redirection.
# Splitting on TAB is safe because the renderer replaces every control
# character (tab included) in all three columns -- see the $act/$addr/$sk
# gsub calls above.
while IFS=$'\t' read -r _act _addr _diff <&3; do
  [ -z "$_act$_addr" ] && continue
  IDX=$((IDX + 1))
  # A REPLACE IS A DESTROY (scripts/up.sh records the same rule), so both the
  # bare `delete` label and every compound carrying it count here.
  case "$_act" in
    delete|replace|*delete*|*replace*) _destructive=1 ;;
    *)                                 _destructive=0 ;;
  esac
  if [ "$APPROVE_ALL" -eq 1 ]; then
    APPROVED="${APPROVED}${_addr}${NL}"
    [ "$_destructive" -eq 1 ] && APPROVED_DESTRUCTIVE="${APPROVED_DESTRUCTIVE}${_addr}${NL}"
    echo "  [$IDX/$COUNT] $_act $_addr — approved by 'a'"
    continue
  fi
  echo "  [$IDX/$COUNT] $_act $_addr"
  [ -n "$_diff" ] && [ "$_diff" != "-" ] && echo "        changes: $_diff"
  while :; do
    printf 'approve: apply this item? [y/n/a/q] > '
    if ! IFS= read -r ANS; then
      # OUT OF ANSWERS MID-WALK. Running out of input is not consent: the
      # operator closed the terminal, the pipe ended, the harness supplied
      # fewer answers than there are items. Every one of those means nobody
      # is there to ask, and the only safe reading is refusal.
      echo >&2
      echo "approve: FAILED — there is nobody left to ask (stdin ended with" >&2
      echo "  $((COUNT - IDX + 1)) item(s) unanswered). Nothing approved." >&2
      echo "  set execution.humanInteraction: false for CI (U7)." >&2
      exit 1
    fi
    case "$ANS" in
      y|Y) APPROVED="${APPROVED}${_addr}${NL}"
           [ "$_destructive" -eq 1 ] && APPROVED_DESTRUCTIVE="${APPROVED_DESTRUCTIVE}${_addr}${NL}"
           break ;;
      n|N) REJECTED=1; echo "        skipped."; break ;;
      a|A) APPROVE_ALL=1; APPROVED="${APPROVED}${_addr}${NL}"
           [ "$_destructive" -eq 1 ] && APPROVED_DESTRUCTIVE="${APPROVED_DESTRUCTIVE}${_addr}${NL}"
           break ;;
      q|Q) echo "approve: QUIT — nothing will be applied." >&2; exit 1 ;;
      *)   echo "        \"$ANS\" is not an answer. y, n, a or q." ;;
    esac
  done
done 3<<<"$ROWS"

APPROVED_COUNT=0
if [ -n "$APPROVED" ]; then
  while IFS= read -r _l; do [ -n "$_l" ] && APPROVED_COUNT=$((APPROVED_COUNT + 1)); done <<<"$APPROVED"
fi

echo
if [ "$APPROVED_COUNT" -eq 0 ]; then
  echo "approve: REFUSED — no items were approved; nothing will be applied." >&2
  exit 1
fi

if [ "$REJECTED" -eq 0 ]; then
  # NOTHING WAS SKIPPED, so there is nothing to target and the saved plan is
  # the better instrument: it is exactly what was reviewed, and applying it
  # whole is atomic. This is the R-9 default, and it is taken even under
  # --partial -- targeting is a cost, not a preference.
  echo "approve: approved all $APPROVED_COUNT item(s) — applying the saved plan atomically."
  exit 0
fi

if [ "$PARTIAL" -eq 0 ]; then
  echo "approve: ABORTED — $((COUNT - APPROVED_COUNT)) item(s) were skipped and" >&2
  echo "  --partial was not given. A saved plan is ATOMIC: it cannot be applied" >&2
  echo "  in part, so the choice is all of it or none (PRD R-9). Nothing applied." >&2
  echo "  re-run with: task up -- --partial    (applies only approved addresses" >&2
  echo "  via -target, which Terraform treats as exceptional)" >&2
  exit 1
fi

# ---- --partial: hand up.sh the approved addresses ----------------------------
# THE SAVED PLAN MUST NOT BE USED FOR THIS, AND THAT IS A MEASURED FACT, not a
# preference. `terraform apply -target=X <saved-plan>` SILENTLY IGNORES
# -target: measured 2026-10-01 on Terraform v1.15.8 AND OpenTofu v1.12.5 with
# a two-resource plan and -target naming one of them -- "Apply complete!
# Resources: 2 added", both in state, NO warning and NO error on either
# binary. So targeting the saved plan would apply every item INCLUDING the
# ones just skipped, while reporting that only the approved ones were applied.
# up.sh therefore applies FROM CONFIGURATION with these -target flags and
# discards the plan; see its partial-apply block.
# --partial MAY TARGET A DESTROY OR A REPLACE, and says so loudly (R-58).
# O-05 refused it, for a reason that was true when written: U8's elevated
# re-type ran in up.sh against THE SAVED PLAN, and --partial discarded that
# plan, so a destroy on the targeted path reached `apply` ungated.
#
# R-46 ENDED THAT, and R-58 is the operator's decision to stop acting as
# though it had not. --partial now plans to a FILE, runs U8's `destroy_gate`
# on that file, and applies that file: `scripts/up.sh` calls `destroy_gate`
# on the re-planned JSON before any apply, so a destroy reached this way is
# re-typed exactly like one in a saved plan -- including a destroy that only
# DRIFT introduced, which the saved-plan route cannot see at all.
#
# SO THE REFUSAL WAS REMOVED AND THE WARNING KEPT. Refusing a thing that is
# gated teaches the operator that the tool's refusals are approximate, and
# the next real refusal then gets argued with. What remains is a NOTICE
# naming every destructive address, so the operator learns what they
# approved before up asks about it. The atomic saved-plan route is still
# the better one for a destroy you meant, and the notice says so rather
# than enforcing it. Two cases pin the lift so it cannot be undone:
# CASE 19 in tests/test_o05_prompts.sh and
# CASE 20 in tests/test_o05_prompts.sh were AMENDED, not deleted. Each
# citation sits on ONE line because check_refs reads that rule per-line.
if [ -n "$APPROVED_DESTRUCTIVE" ]; then
  echo "approve: NOTE — the approved set includes a destroy or a replace (U8)." >&2
  while IFS= read -r _l; do [ -n "$_l" ] && echo "    $_l" >&2; done <<<"$APPROVED_DESTRUCTIVE"
  echo "  This is NOT refused. --partial re-plans to a file and U8's destroy" >&2
  echo "  gate runs on that file before anything is applied, so each address" >&2
  echo "  above is gated at APPLY rather than here -- and HOW depends on" >&2
  echo "  execution.confirmDestroy: FALSE makes up ask you to re-type the" >&2
  echo "  address, or refuse when nobody can be asked; TRUE applies on sight." >&2
  echo "  Nothing has been applied yet." >&2
  echo "  To avoid the destroy entirely, re-run and SKIP those items." >&2
  echo "  To apply the plan you actually reviewed, drop --partial instead." >&2
fi

if ! printf '%s' "$APPROVED" > "$TARGETS_FILE"; then
  echo "approve: FAILED — could not write $TARGETS_FILE; nothing approved." >&2
  rm -f "$TARGETS_FILE" 2>/dev/null
  exit 1
fi
if [ ! -s "$TARGETS_FILE" ]; then
  echo "approve: FAILED — $TARGETS_FILE is empty after writing it." >&2
  echo "  an empty target list is not 'apply nothing' to terraform." >&2
  rm -f "$TARGETS_FILE" 2>/dev/null
  exit 1
fi
echo "approve: PARTIAL — $APPROVED_COUNT of $COUNT item(s) approved."
echo "  these will be applied with -target, which Terraform flags as"
echo "  exceptional (PRD R-9; the U5 targeting caveat applies):"
while IFS= read -r _l; do [ -n "$_l" ] && echo "    -target=$_l"; done <<<"$APPROVED"
echo "  the saved plan is NOT used for a targeted apply — terraform and tofu"
echo "  both IGNORE -target when given a saved plan, which would apply the"
echo "  skipped items too. up.sh re-plans from configuration instead."
exit 0
