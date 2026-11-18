#!/usr/bin/env bash
# =============================================================================
# scripts/up.sh — the `up` task (M-07, PRD §10 U1/U7/U8, PRD §13).
#
# THE ONLY TASK IN THIS REPO THAT CHANGES INFRASTRUCTURE. Everything below is
# arranged around what must NOT happen.
#
# IT APPLIES THE SAVED PLAN AND NEVER RE-PLANS. `task plan` (M-06) writes
# `tfplan`; this applies exactly that file, so what the operator reviewed is
# what runs. Re-planning here would apply a plan nobody ever saw — the state or
# the configuration may have moved since — and would silently defeat the review
# step that U1 exists to provide.
#
# TERRAFORM PROVIDES NO APPROVAL STEP HERE. `terraform apply <planfile>` is
# ALREADY non-interactive: it does not prompt, because the plan file is taken
# as the decision. So every gate in this task is one this script implements.
# That is the opposite of the bare `terraform apply` most people picture, and
# it is why `-auto-approve` is not passed anywhere below — with a saved plan it
# would be meaningless, and writing it would imply a prompt that does not exist.
#
# THE THREE GATES:
#   U1 (PRD.md:248) apply requires interactive approval by default.
#   U7 (PRD.md:250) `execution.humanInteraction: false` applies the saved plan
#      non-interactively. Local default true, CI default false.
#   U8 (PRD.md:251) any delete/replace needs `execution.confirmDestroy: true`
#      OR an interactive elevated confirmation (re-type the address). With
#      humanInteraction:false AND confirmDestroy:false a plan containing
#      destroys FAILS FAST "instead of nuking silently".
#
# A REPLACE IS A DESTROY. terraform encodes it as `["delete","create"]` in
# `resource_changes[].change.actions`, so a check that looked only for a lone
# "delete" would let a cluster be destroyed and rebuilt with no gate. DL-6
# makes exactly that the egress toggle's behaviour, so it is the common case,
# not a corner one.
#
# U6 (per-item prompting) belongs to `scripts/approve.sh`, Tracker O-04, WHICH
# HAS SHIPPED. It renders the per-item rows and holds the approval; the
# `y`/`n`/`a`/`q` prompts themselves are O-05. This script DELEGATES to it when
# present and otherwise applies U1's coarse whole-plan approval, saying so —
# the absent case is now reached only by a sandbox that omits the file, which
# tests/test_m07_up.sh does deliberately to exercise that branch.
# (This paragraph said "is not built yet" and "a finer gate that does not exist
# yet" for a full round AFTER the file landed. The round-1 fix corrected the
# identical sentence further down this file and stopped there — exactly the
# R-30 rule "grep for it, the same sentence is usually copy-pasted".) The seam is asserted by CASE 14 in tests/test_m07_up.sh, which is
# why that citation ends mid-sentence: a trailing period is absorbed into
# the filename token (`.` is a legal path character), so the reference
# stops ending in `.sh` and the gate reports it malformed. Third time.
#
# Usage: bash scripts/up.sh
#        INPUT=inputs/mine.yaml bash scripts/up.sh
#        PLAN_OUT=/tmp/p.tfplan bash scripts/up.sh
# =============================================================================
set -uo pipefail

# Refused rather than silently dropped — M-06's review found this class reached
# all the way through the Taskfile, where go-task ate `--` args entirely.
# O-05 ADDED EXACTLY ONE ACCEPTED ARGUMENT, `--partial`, and the allowlist is
# deliberately an allowlist: the reason this guard exists is that an arbitrary
# `-target=...` smuggled through `task up --` would bypass the reviewed plan,
# so widening it to "anything starting with --" would reopen what it closed.
PARTIAL=0
PARTIAL_TARGETS=""
for __a in "$@"; do
  case "$__a" in
    --partial) PARTIAL=1 ;;
    *)
      echo "up: FAILED — unknown argument \"$__a\"; this task takes none except --partial." >&2
      echo "  for a targeted apply, use the per-level tasks: task up:<level>" >&2
      echo "  (or task up:incremental) — Tracker M-10/PRD U5." >&2
      echo "  to apply only the items you approve in the per-item walk:" >&2
      echo "      task up -- --partial          (PRD R-9; exceptional)" >&2
      exit 1 ;;
  esac
done

_src_dir="${BASH_SOURCE[0]%/*}"
[ "$_src_dir" = "${BASH_SOURCE[0]}" ] && _src_dir="."
PROJECT_DIR="$(cd "$_src_dir/.." && pwd)" || {
  echo "up: cannot resolve the project directory from '${BASH_SOURCE[0]}'" >&2
  exit 2
}
cd "$PROJECT_DIR" || exit 2

INPUT="${INPUT:-inputs/input.example.yaml}"
PLAN_OUT="${PLAN_OUT:-tfplan}"


# ---- the IaC binary ---------------------------------------------------------
IAC=""
if command -v terraform >/dev/null 2>&1; then IAC="terraform"
elif command -v tofu >/dev/null 2>&1; then IAC="tofu"
else
  echo "up: FAILED — neither terraform nor tofu is on PATH." >&2
  echo "  install terraform (https://developer.hashicorp.com/terraform/install)" >&2
  echo "  or tofu (https://opentofu.org/docs/intro/install/), then re-run." >&2
  exit 1
fi
echo "up: using $IAC ($(command -v "$IAC"))"

# ---- preconditions ----------------------------------------------------------
# Providers and backend are initialised by DIFFERENT tasks, so `.terraform/`
# alone does not imply both: `task install` runs `init -backend=false` and
# leaves no `.terraform/terraform.tfstate`. Checked here so the failure names
# this repo's tasks instead of relaying terraform's, whose backend advice
# contradicts this repo's `-backend-config`-from-YAML flow (C-03/DL-T1).
if [ ! -d ".terraform" ]; then
  echo "up: FAILED — providers are not initialised (no .terraform/)." >&2
  echo "  run: task install   (providers from the committed lock)" >&2
  exit 1
fi
if [ ! -f ".terraform/terraform.tfstate" ]; then
  echo "up: FAILED — the backend is not initialised, so state cannot be read." >&2
  echo "  run: task init      (backend settings from input.yaml)" >&2
  exit 1
fi
if [ ! -f "$INPUT" ]; then
  echo "up: FAILED — the input file \"$INPUT\" does not exist." >&2
  echo "  pass another with: INPUT=inputs/your.yaml task up" >&2
  exit 1
fi

# ---- the saved plan ---------------------------------------------------------
if [ ! -f "$PLAN_OUT" ]; then
  echo "up: FAILED — no saved plan at $PLAN_OUT, so there is nothing that was" >&2
  echo "  reviewed to apply. This task never plans for itself, on purpose:" >&2
  echo "  applying a freshly-made plan would apply something you never saw." >&2
  echo "  run: task plan      (writes $PLAN_OUT)" >&2
  exit 1
fi

# ---- execution.* ------------------------------------------------------------
# Defaults MATCH THE PRD when the key is absent or null, rather than defaulting
# to the permissive value: humanInteraction true (ask), confirmDestroy false
# (refuse). A missing key must never be the one that lets a destroy through.
# `yq` is a precondition for the same reason `jq` is, though the consequence is
# milder: without it `read_flag` silently returns the DEFAULTS, so a CI box
# whose input.yaml says humanInteraction:false is told to "set
# execution.humanInteraction: false for CI" — advice it has already taken. That
# is fail-CLOSED (the defaults are the safe values) but it sends the operator
# after a setting that is already correct. task preflight checks for yq too.
if ! command -v yq >/dev/null 2>&1; then
  echo "up: FAILED — yq is not on PATH, so execution.* cannot be read from" >&2
  echo "  $INPUT and this task would silently use its defaults." >&2
  echo "  install yq, then re-run. (task preflight checks for it.)" >&2
  exit 1
fi

read_flag() {  # read_flag <yq-path> <default>
  local v
  v="$(yq -r "$1" "$INPUT" 2>/dev/null)" || v=""
  case "$v" in
    true|false) printf '%s' "$v" ;;
    *) printf '%s' "$2" ;;
  esac
}
HUMAN="$(read_flag '.execution.humanInteraction' true)"
CONFIRM_DESTROY="$(read_flag '.execution.confirmDestroy' false)"
echo "up: execution.humanInteraction=$HUMAN execution.confirmDestroy=$CONFIRM_DESTROY"

# ---- what the plan would destroy --------------------------------------------
# Read from the plan JSON rather than from terraform's prose, so the gate is
# data-driven and survives wording changes. NOT a pipeline: `show` writes a
# large document and `jq` exits as soon as it is satisfied, which under
# `pipefail` surfaces as SIGPIPE/141 — R-34's flake, which cost hours in M-05.
#
# EVERY FAILURE HERE IS FAIL-CLOSED, and the first version was fail-OPEN in
# three separate ways — the worst defect in this item, because it is a route to
# `apply` with NO gate at all. It captured `2>&1`, folding terraform's stderr
# into the document so one warning line made it unparsable; it sent jq's own
# errors to /dev/null and ignored jq's exit status; and it never checked that
# jq was installed. Any of those yielded an EMPTY destroy list, which reads
# exactly like "this plan destroys nothing" — so a plan REPLACING the AKS
# cluster applied with confirmDestroy:false. Measured, all three.
#
# The rule this encodes: "I could not determine what this plan destroys" must
# never be treated as "it destroys nothing". Stated as a rule rather than as a
# claim of completeness — an earlier version of this comment said "every way
# the read can go wrong", which was a quantified claim I had not derived, and
# review then found one that still slipped through (a non-array
# resource_changes). The checks below are the ones that have been MEASURED to
# refuse; treat the list as evidence, not as a proof of exhaustiveness.
if ! command -v jq >/dev/null 2>&1; then
  echo "up: FAILED — jq is not on PATH, so this task cannot determine what the" >&2
  echo "  plan destroys, and it will not apply a plan it has not inspected." >&2
  echo "  install jq, then re-run. (task preflight checks for it.)" >&2
  exit 1
fi

# stderr is NOT captured and NOT redirected: it flows straight to the
# operator's terminal, which keeps it visible while keeping it out of the
# document. Capturing `2>&1` was the original defect — one warning line from
# terraform made the JSON unparsable, and the failure was silent. A temp file
# would work too, but it needs `mktemp`, and every external binary this script
# requires is one more thing that can be absent on the machine that matters.
# ---- READING A PLAN, AS A FUNCTION so it can run TWICE (R-46) --------------
# Extracted for exactly the reason destroy_gate was extracted at O-05, and the
# reason is worth stating because the alternative is what keeps happening: a
# second copy of a rule is how two copies drift. `--partial` now writes its own
# plan FILE and must read it back under the SAME rules as the reviewed one --
# the rc check, the single-document requirement, the shape guard, the known-
# action enum. Any of those applied to one plan and not the other is a hole
# with a comment claiming otherwise.
# Writes the validated document to STDOUT; returns non-zero having explained
# itself on stderr.
read_plan_json() {   # read_plan_json <plan-file>
  local _file="$1" _json _rc
  _json="$("$IAC" show -json "$_file")"
  _rc=$?
  if [ "$_rc" -ne 0 ]; then
    echo "up: FAILED — '$IAC show -json $_file' exited $_rc (see above)." >&2
    echo "  the plan may be from a different version; re-run: task plan" >&2
    return 1
  fi
# The document must actually BE a plan. Junk stdout, or a resource_changes of
# the wrong type, previously produced an empty list and a silent pass. A plan
# that legitimately has NO resource changes is a different thing and is
# accepted — see below.
# TYPE-CHECKED, not just present. `has("resource_changes")` is true for ANY
# value, and `.resource_changes[]?` swallows the error for null, a string, a
# number and a bool — only an OBJECT errors, which is why the wrong-shape case
# was caught downstream by accident rather than here by design. A string value
# therefore produced an empty destroy list and applied UNGUARDED; measured.
# ELEMENT-LEVEL, not just container-level. Type-checking only the array was
# the SAME defect one layer in: `(.change.actions // [])` treats a null or
# absent `actions` as "no actions", so an element the script could not read was
# counted as harmless. Measured on the real script before this line existed —
# a plan whose first change had `"actions": null` and whose second had no
# `change` key at all APPLIED with confirmDestroy:false. `all()` over the
# elements is what makes "I could not read this element" a REFUSAL rather than
# a silent zero. It also subsumes the non-object-element case: `.change` on a
# number raises, `all` propagates it, and `jq -e` exits non-zero.
# The container clause is an EQUIVALENT MUTANT given the element clause —
# `.resource_changes[]` already raises for a string, a number, an object or a
# missing key, so `all()` alone refuses every shape the first half rejects.
# Kept because it states the contract the reader needs and keeps the failure
# message honest about which half failed; NOT counted among the caught
# mutations (R-30), because removing it changes no outcome I can construct.
# ABSENT is legal; PRESENT-BUT-WRONG is not. terraform marshals
# `resource_changes` with `omitempty`, so a plan with no resource changes at
# all OMITS THE KEY — measured on real terraform against a resource-free
# config, which emits `applyable/complete/format_version/...` and no
# `resource_changes`. An earlier version of this guard required the key, which
# refused that plan and told the operator to "re-run: task plan" — advice that
# reproduces the identical document and can never succeed. It also contradicted
# scripts/plan.sh, which tells the operator an empty plan is applyable as a
# no-op. Reachable here whenever config and state hold zero resources: every
# level `lifecycle.create:false`, and the terminal state after `decommission`.
#
# That was over-correction, not caution: the fix for a fail-OPEN guard made it
# refuse a legitimate plan.
#
# THE DOCUMENT MUST BE A PLAN BEFORE ANY KEY IS ASKED ABOUT. An earlier version
# of this comment claimed "`has()` is false ONLY when the key is omitted" — that
# is WRONG, and the correction is the whole reason for the first clause below:
# `null | has("x")` returns FALSE rather than raising, so a bare `null` on
# stdout took the ABSENT branch, produced an empty destroy list and reached
# `apply` ungated. Measured. `{"hello":"world"}` did the same. That hole was
# opened by the fix for the previous one, which is why the shape is checked
# first and the key second.
#
# `format_version` is the marker: `terraform show -json` emits it on every
# plan, including the zero-resource plan this guard exists to let through
# (verified against real terraform). Requiring it refuses any document that is
# not a plan at all, without re-refusing the empty one.
if ! jq -e -s 'length == 1
            and (.[0]
                 | if (type != "object") or (has("format_version") | not) then false
                   elif (has("resource_changes") | not) then true
                   else (.resource_changes | type == "array")
                        and all(.resource_changes[];
                                  (.change.actions | type) == "array"
                                  and all(.change.actions[];
                                            . == "no-op" or . == "create"
                                            or . == "read"  or . == "update"
                                            or . == "delete" or . == "forget"))
                   end)' \
     <<<"$_json" >/dev/null; then
  echo "up: FAILED — this does not read as a terraform plan document, or its" >&2
  echo "  resource_changes is not an array of changes each with an actions" >&2
  echo "  array of KNOWN actions (no-op/create/read/update/delete/forget)." >&2
  echo "  What this plan destroys cannot be determined, so it will not be" >&2
  echo "  applied (U8)." >&2
  echo "  if a newer terraform has added an action, this task must be taught" >&2
  echo "  it — whether it destroys — before it can apply such a plan." >&2
  echo "  re-run: task plan" >&2
  return 1
fi
  printf '%s' "$_json"
  return 0
}

SHOW_JSON="$(read_plan_json "$PLAN_OUT")" || exit 1
# No `// []` fallback here any more: the guard above has already established
# that every element has an ARRAY `actions` whose every member is one of the
# six actions this script knows, so a fallback could only mask a case that is
# now impossible — and a fallback that can only hide things is how the
# element-level fail-open got in.
#
# THE MEMBER CHECK IS WHY `index("delete")` BELOW IS TRUSTWORTHY. `index` is
# spelling- and case-exact and searches for the STRING among the members, so
# `[["delete"]]`, `[{"delete":true}]`, `[null]` and `["Delete"]` all answer
# "no delete here" — measured applying with confirmDestroy:false before the
# member check landed (M-07 re-validation, 2026-09-17). Unreachable from real
# terraform, whose action field is a typed enum; kept because the plausible
# version of it is not constructible-only — a future terraform that RENAMES
# or adds a destroying action would make this same read answer "destroys
# nothing", and the enum turns that into a refusal that names the problem.
#
# THE GUARD ABOVE IS THE PRIMARY ONE; the two protections here are DEFENCE IN
# DEPTH behind it, and the R-30 disposition is recorded exactly rather than
# loosely, because it took two passes to get right:
#   * dropping the element `all(...)` clause above ENTIRELY is CAUGHT (12
#     assertions) — the fixtures put the potential destroy BEHIND the
#     unreadable element, so the gate cannot fire on something it could read
#     instead. Its two halves do NOT score alike, and the difference is
#     recorded rather than averaged: dropping only the MEMBER enum is CAUGHT
#     (8 assertions), while dropping only the `(.change.actions | type) ==
#     "array"` half SURVIVES — iterating a null, number or object `actions`
#     makes the enum's own `all()` ERROR, jq -e reports that as a non-zero
#     status, and this branch reads it as a refusal. So that half is an
#     equivalent mutant GIVEN the enum, kept as defence in depth like the
#     others here. This figure read "CAUGHT (4 assertions)" until the member
#     enum landed (M-07 re-validation, 2026-09-17) and had to be re-measured:
#     every count in this block moves when a fixture is added, which is why
#     they are derived on each change and never carried over;
#   * restoring a `// []` fallback here, or ignoring this jq's exit status,
#     each SURVIVES ON ITS OWN — not because they are untested, but because the
#     `all()` guard has already refused every input that would reach them.
#     They are equivalent mutants GIVEN that guard, and must not be counted
#     among the caught mutations;
#   * removing all three TOGETHER is CAUGHT, which is what shows the set is
#     load-bearing while no member is individually necessary.
#
# MULTI-DOCUMENT STDOUT is closed by `-s` plus `length == 1` in the guard
# ABOVE — nothing else. An earlier version of this comment credited a numeric
# check on the destroy count; that check was deleted when the count became
# arithmetic, so the sentence described a mechanism the file no longer had,
# and a maintainer trusting it could have removed the slurp guard believing
# something backstopped it. `jq -e` takes its status from the LAST document,
# so without `length == 1` a two-document stdout is validated on the first and
# scanned on both. `terraform show -json` emits exactly one document anyway,
# and trailing non-JSON is refused as a parse error.
# A first draft of this note called the exit-status check equivalent outright.
# That was true only while `all()` stood, and stating it unconditionally would
# have licensed deleting whichever one someone looked at second.
#
# SCOPE DECISION, MADE ONCE FOR THE WHOLE FAMILY (M-07, hardened across a
# long series of review rounds, each closing one more shape — no count is
# given here because the records disagree: M-07's tracker row enumerates
# seven routes plus one over-correction, commit db3f6b3 says eight, and
# both give twelve rounds. This line said "nine" until M-10, which had to
# edit this file anyway and so retired the figure instead of deferring it
# again). Stated as a PROPERTY that matches the
# rule, because an earlier version claimed the property "an address the
# operator can SEE and RE-TYPE" while implementing only "no control
# character" — and a property wider than its rule does not end the series, it
# just classifies the next round.
#
# THE PROPERTY: a counted destroy's address must survive the jq -> bash
# crossing intact and must not corrupt line-oriented output. `< 32 or == 127`
# implements exactly that and nothing more.
#
# VISUAL SPOOFING IS OUT OF SCOPE, deliberately and permanently. A U+202E
# override, a zero-width space or a non-breaking space all render misleadingly
# while crossing the boundary byte-for-byte, and no charset rule can close the
# class — printable homoglyphs (Cyrillic `а` in `module.аks`) defeat any such
# rule while being indistinguishable on screen. Widening toward "printable
# ASCII" would also be an over-correction: `café` is a legitimate `for_each`
# key.
#
# MEASURED, not assumed: real terraform renders index keys through Go's `%q`,
# so a newline in a key arrives as the two characters `\` `n`, U+202E/U+200B/
# U+00A0 arrive as escaped TEXT, and `café` arrives raw. So (a) no raw control
# character is producible by `terraform show -json`, making this rule
# defence-in-depth against a forged or corrupt plan file, and (b) the rule
# provably cannot reject a legitimate address.
#
# Any future shape in this family is either refused by the rule below, or is a
# defect IN THE RULE, or is visual spoofing and therefore out of scope. It is
# not a new patch site. A maintainer who wants to revisit that belongs here,
# in this one place.
#
# ONE EXPRESSION PRODUCES THE NAMES, AND THE COUNT IS DERIVED FROM IT. This is
# the invariant the previous four rounds kept missing one shape at a time: the
# count and the names were computed separately, so any destroy whose address
# was not the shape the gate assumed made them disagree, and each fix closed
# only the shape its fixture encoded. Empty addresses (round 7), then an
# address beginning with a NEWLINE (round 8) — which splits into lines the
# old counter re-balanced, so the agreement check passed, the listing looked
# entirely normal, and FIRST_DESTROY was empty, letting a bare ENTER satisfy
# the elevated confirmation. Measured: apply ran with confirmDestroy:false.
#
# R-30 disposition for the three clauses, re-derived — the previous version of
# this note got all three of its facts wrong, which is precisely why the rule
# says comments are claims: dropping the NON-EMPTY clause is CAUGHT (4);
# dropping the CONTROL-CHARACTER clause is CAUGHT (16) — the note called it
# the "single-line" clause, a name left over from the round-8 rule, and put
# its count at 2, which is the count for a different mutation (dropping DEL);
# and dropping the STRING-TYPE clause SURVIVES, an equivalent mutant, because
# `explode` raises on a non-string input and the surrounding `if !` already
# refuses on a jq error — the note credited `test()`, which this file no
# longer contains at all, so anyone auditing the equivalence would have been
# reasoning from a function that is not here. The verdict was right and every
# supporting fact was wrong. The clause is kept because it states the contract
# explicitly and because the equivalence depends on clause ORDER, which a
# later edit could change without noticing. Not counted among the caught
# mutations.
#
# THE RULE: every counted destroy must have an `address` the operator can SEE
# and RE-TYPE — a string, non-empty, and free of CONTROL CHARACTERS. Anything
# else is an error, not a silently-shorter list, because a destroy this script
# cannot name is one the operator cannot review or confirm.
#
# "No control characters" rather than "no newline", and that widening is the
# whole point. A newline-only rule was an eighth patch: a NUL byte passes it
# (type string, length 1, no newline) and then vanishes where jq's domain ends
# — bash COMMAND SUBSTITUTION SILENTLY DROPS NUL BYTES, so the name arrived
# empty, the counting loop's `[ -n ]` dropped the line, and the count
# under-read by one. Measured: a single NUL-addressed REPLACE skipped the U8
# block entirely and applied with confirmDestroy:false, in both the
# interactive and humanInteraction:false directions. A carriage return did not
# bypass the gate but overprinted the address on the terminal, so the operator
# was shown a resource that was not the one in the plan.
#
# NOT "the count cannot diverge from the names" — an earlier version of this
# comment said exactly that and was falsified by the NUL case. The honest
# statement names the boundary: JQ guarantees the names it emits; the names
# then cross into bash through command substitution and a `[ -n ]` filter, and
# THAT crossing is lossy for control characters. The rule holds because
# nothing survives jq that the crossing could lose — not because the crossing
# is safe.
#
# `index("delete")` catches BOTH a lone delete and a replace's
# ["delete","create"] / ["create","delete"] (create_before_destroy), and
# deposed entries. It deliberately does NOT gate `forget`: a `forget` action
# drops a resource from state without touching infrastructure, which is what
# this repo's RETAIN path does.
# (This said "`removed {}` with destroy=false is this repo's RETAIN path
# (removed.tf)". O-03 FALSIFIED that — `removed {}` is mutually exclusive with a
# count-driven module block on both engines and rejects `for_each`, retain is
# `task retain` / `terraform state rm`, and CLAUDE.md states there is no
# removed.tf. O-03's "47-site re-point" missed this one and the twin in
# tests/test_m07_up.sh; both found by the O-04 round-2 review.)
# The gate is unchanged either way: `forget` drops a resource
# from state without touching infrastructure — nothing is destroyed, so there
# is nothing for U8 to guard. Do not "fix" that by adding it.
# ---- U8's destroy gate, AS A FUNCTION so it can run TWICE ------------------
# Extracted at O-05. It used to be straight-line code that ran once, against
# the saved plan. `--partial` then DISCARDS that plan and builds a different
# one, so a destroy introduced by the re-plan -- through drift, or through a
# different input file -- would have been gated by nothing but terraform's
# generic "Enter a value:" prompt, which is exactly the reflex keystroke U8's
# address re-type exists to defeat. Round-1 review raised this (F6); the
# alternative was a second copy of the rule, which is how two copies drift.
# Takes the `show -json` of the plan to gate. Returns non-zero to refuse.
destroy_gate() {
  local _json="$1" _destroys _count=0 _addr _first _typed
  if ! _destroys="$(jq -r '
    [ .resource_changes[]? | select(.change.actions | index("delete")) ] as $d
    | ($d | map(select((.address | type) != "string"      # equivalent-mutant: see note
                       or (.address | length) == 0
                       or (.address | explode
                           | any(. < 32 or . == 127)))) | length) as $unusable
    | if $unusable > 0 then
        error("\($unusable) destroy(s) have an address that cannot be shown")
      else $d[].address
      end' <<<"$_json")"; then
    echo "up: FAILED — this plan destroys resources whose addresses cannot be" >&2
    echo "  shown (missing, empty, or spanning lines), so they cannot be" >&2
    echo "  reviewed or confirmed. Refusing (U8)." >&2
    return 1
  fi

  # Counted FROM THE NAMES. The `[ -n ]` filter is what turns a name lost in
  # transit into a lost COUNT, so it is safe only because the rule above
  # guarantees nothing jq emits can arrive empty. That is a dependency between
  # two places, written down here because it is not visible from either alone.
  _count=0
  while IFS= read -r _addr; do
    [ -n "$_addr" ] && _count=$((_count + 1))
  done <<<"$_destroys"

  # ---- U8: destroy safety ------------------------------------------------------
  if [ "$_count" -gt 0 ]; then
    echo "up: this plan _destroys or REPLACES ($_count):"
    # A read loop, not `printf '%s\n' $_destroys`: unquoted, an address with a
    # space in it — `module.access.azurerm_role_assignment.this["my key"]` is
    # legal — was split across lines, so the listing misreported what was about
    # to be destroyed and the address the operator is asked to re-type was
    # unreadable.
    while IFS= read -r _addr; do
      [ -n "$_addr" ] && echo "  $_addr"
    done <<<"$_destroys"
    if [ "$CONFIRM_DESTROY" = "true" ]; then
      echo "up: execution.confirmDestroy=true — destroy permitted (U8)."
    elif [ "$HUMAN" != "true" ]; then
      # U8's headline: the non-interactive, unconfirmed case must not proceed.
      echo "up: FAILED — this plan destroys or replaces resources, but" >&2
      echo "  execution.humanInteraction=false and execution.confirmDestroy=false." >&2
      echo "  Refusing to destroy without a confirmation nobody can give (U8)." >&2
      echo "  set execution.confirmDestroy: true to allow it, or re-plan." >&2
      return 1
    elif [ ! -t 0 ]; then
      echo "up: FAILED — a destroy needs confirmation and stdin is not a" >&2
      echo "  terminal, so there is nobody to ask (U8)." >&2
      echo "  set execution.confirmDestroy: true for unattended runs." >&2
      return 1
    else
      # Elevated confirmation: re-type the address. Deliberately NOT y/n — the
      # point is that it cannot be satisfied by a reflex keystroke.
      # A here-string into `read`, not `| head -1`: both are builtins, so this
      # forks nothing and cannot take SIGPIPE under `pipefail` (R-34). It also
      # removes a dependency on `head` being present, which the suite only
      # satisfied by accident through a second PATH entry.
      IFS= read -r _first <<<"$_destroys"
      echo "up: to confirm, re-type this address exactly:"
      echo "      $_first"
      printf 'up: address> '
      IFS= read -r _typed || _typed=""
      if [ "$_typed" != "$_first" ]; then
        echo "up: ABORTED — that does not match; nothing was applied." >&2
        return 1
      fi
      echo "up: destroy confirmed (U8)."
    fi
  fi
  return 0
}

destroy_gate "$SHOW_JSON" || exit 1

# ---- U1 / U6 / U7: approval --------------------------------------------------
if [ "$HUMAN" != "true" ] && [ "$PARTIAL" -eq 1 ]; then
  # --partial SELECTS items during the per-item walk. With humanInteraction
  # false there IS no walk, so there is no selection -- and silently applying
  # the WHOLE plan under a flag that says "partial" is the worst reading of
  # an ambiguous request. Refuse instead of guessing which half they meant.
  echo "up: FAILED — --partial needs the per-item walk to choose items, but" >&2
  echo "  execution.humanInteraction=false, so there is nobody to choose (U7)." >&2
  echo "  drop --partial to apply the whole saved plan, or set" >&2
  echo "  execution.humanInteraction: true to select items." >&2
  exit 1
fi

if [ "$HUMAN" != "true" ]; then
  echo "up: execution.humanInteraction=false — applying the saved plan (U7)."
elif [ -f "scripts/approve.sh" ]; then
  # U6's per-item gate (O-04). It owns the prompting, including whether it can
  # run without a terminal, so this delegates BEFORE the tty check below.
  echo "up: per-item review via scripts/approve.sh (U6 — O-04 rendered the"
  echo "  rows, O-05 added the y/n/a/q walk and --partial)."
  if [ "$PARTIAL" -eq 1 ]; then
    APPROVE_ARGS="--partial"
  else
    APPROVE_ARGS=""
  fi
  # shellcheck disable=SC2086 -- APPROVE_ARGS is a controlled literal, not input
  if ! bash scripts/approve.sh $APPROVE_ARGS "$PLAN_OUT"; then
    echo "up: ABORTED — approval was refused; nothing was applied." >&2
    exit 1
  fi
  # approve.sh writes this ONLY when items were skipped under --partial. Its
  # absence means "apply the saved plan whole", which is the default and the
  # safer instrument.
  #
  # R-51: AND THIS INVOCATION MUST HAVE ASKED FOR A SELECTION. Until R-51 this
  # read the side-channel file alone and never consulted $PARTIAL, so whatever
  # wrote the file decided whether the apply was targeted -- O-08 round 13
  # reproduced it with a stub approve.sh and a plain `up.sh`, no flag. It was
  # never a live bug: scripts/approve.sh removes the file before its walk and
  # refuses if the removal fails, so with the shipped pair the file cannot be
  # here when $PARTIAL is 0, and that is why this must not be recorded as one.
  # It was a guarantee resting entirely on a cross-SCRIPT invariant, with no
  # defence on this side of it. Now both sides have to agree.
  if [ -s "${PLAN_OUT}.targets" ] && [ "$PARTIAL" -eq 1 ]; then
    PARTIAL_TARGETS="${PLAN_OUT}.targets"
  elif [ -s "${PLAN_OUT}.targets" ]; then
    # REFUSES rather than quietly applying the saved plan whole. The whole-plan
    # reading is defensible -- the plan was just approved item by item -- but
    # reaching this line means the invariant above is ALREADY broken, and this
    # script answers "the flag and the world disagree" by stopping: the same
    # answer it gives --partial with humanInteraction:false, and --partial with
    # no approve.sh. Guessing which half of an ambiguous request was meant is
    # the thing those two refusals exist to avoid.
    echo "up: FAILED — ${PLAN_OUT}.targets names a SELECTION of items, but this" >&2
    echo "  run was not given --partial, so nothing in it chose that selection." >&2
    echo "  scripts/approve.sh deletes that file before every walk, so finding" >&2
    echo "  it here means it came from somewhere else — an approve.sh that is" >&2
    echo "  not the one this repo ships, or a writer racing it." >&2
    echo "  Nothing was applied. Delete ${PLAN_OUT}.targets and re-run. If you" >&2
    echo "  meant to select items, re-run with --partial and choose them in the" >&2
    echo "  walk — approve.sh deletes this file and writes its own; passing" >&2
    echo "  --partial does NOT apply the selection sitting in it now." >&2
    exit 1
  fi
elif [ "$PARTIAL" -eq 1 ]; then
  # --partial SELECTS items during the per-item walk, and the walk lives in
  # scripts/approve.sh. Without that file there is no selection, so the U1
  # fallback below would apply the WHOLE plan on a single `type yes` -- under
  # a flag that says "partial". That is the same worst-reading-of-an-ambiguous
  # -request this script already refuses for humanInteraction:false, and it is
  # refused here for the same stated reason (round-1 F7). Unreachable in the
  # shipped repo, because approve.sh is committed; the fallback branch is real
  # and tested, so the hole would be real too.
  echo "up: FAILED — --partial needs the per-item walk, and" >&2
  echo "  scripts/approve.sh is not present here, so there is no walk and no" >&2
  echo "  selection. Refusing rather than applying the whole plan under a flag" >&2
  echo "  that says partial. Drop --partial to apply it all." >&2
  exit 1
elif [ ! -t 0 ]; then
  echo "up: FAILED — execution.humanInteraction=true means this task asks" >&2
  echo "  before applying, but stdin is not a terminal, so there is nobody to" >&2
  echo "  ask and it will not guess." >&2
  echo "  set execution.humanInteraction: false for CI (U7)." >&2
  exit 1
else
  # U1's coarse whole-plan gate, used when approve.sh is absent.
  # REACHED ONLY WHEN scripts/approve.sh IS ABSENT, which in this repo means a
  # sandbox that omits it (tests/test_m07_up.sh does exactly that to exercise
  # this branch). O-04 has shipped the file; the old wording said it "will add"
  # it, which stopped being true the day it landed — R-30 holds a comment to the
  # same standard as code.
  echo "up: scripts/approve.sh is not present here, so the per-item gate (U6,"
  echo "  Tracker O-04) cannot run. Falling back to whole-plan approval (U1)."
  printf 'up: apply the saved plan? type yes> '
  IFS= read -r ANSWER || ANSWER=""
  if [ "$ANSWER" != "yes" ]; then
    echo "up: ABORTED — not applied." >&2
    exit 1
  fi
fi

# ---- apply -------------------------------------------------------------------
# `consume_plan` VERIFIES, the same discipline M-06 arrived at after printing an
# unverified claim: the plan is removed whether the apply succeeds OR fails,
# because a partial apply has moved state and that plan is now stale. Leaving
# it would let a second `task up` apply a plan that no longer matches reality.
consume_plan() {
  [ -e "$PLAN_OUT" ] || return 0
  rm -f "$PLAN_OUT" 2>/dev/null
  if [ -e "$PLAN_OUT" ]; then
    echo "up: WARNING — could not remove the applied plan ($PLAN_OUT)." >&2
    echo "  delete it by hand: re-applying it would apply a stale plan." >&2
    return 1
  fi
  return 0
}

# ---- --partial: a TARGETED apply, FROM CONFIGURATION, never from the plan ---
# THE SAVED PLAN CANNOT BE TARGETED, AND THAT IS MEASURED, not assumed.
# `terraform apply -target=X <saved-plan>` SILENTLY IGNORES -target: measured
# 2026-10-01 on Terraform v1.15.8 AND OpenTofu v1.12.5 with a two-resource
# plan and -target naming one of them -- "Apply complete! Resources: 2 added",
# both resources in state, NO warning and NO error on either binary. Handing
# the saved plan to a targeted apply would therefore apply the items the
# operator JUST SKIPPED, while printing that only the approved ones were
# applied. That is worse than having no --partial at all, so this branch
# re-plans from configuration and the saved plan is discarded.
# R-46 CHANGED WHAT THIS BLOCK DOES, AND THE REASON IS NOT TIDINESS.
# Until R-46 this ran `apply -target=... ` straight from configuration with no
# -auto-approve, and leaned on terraform's own "Do you want to perform these
# actions?" as the only gate on whatever the re-plan contained. That is the
# reflex keystroke U8's address re-type exists to defeat, and F6 (O-05 round 1)
# named the hole: a destroy introduced by DRIFT -- in nobody's reviewed plan,
# nobody's approval -- reached apply gated by nothing stronger.
# OPERATOR RULING (2026-11-11): plan to a FILE, run destroy_gate on THAT file,
# apply THAT file. Which also removes -target from the apply, so the "-target
# is silently ignored with a saved plan" trap above cannot be re-entered by a
# later edit: there is no -target left on the apply to be ignored.
# WHAT THIS COSTS, STATED RATHER THAN DISCOVERED LATER: applying a plan FILE
# never prompts, so terraform's own question is gone and up.sh has to ask it.
# It does, below. Without that, this row would have closed the destroy hole by
# opening a quieter one -- a drift-introduced UPDATE applying unseen.
if [ -n "$PARTIAL_TARGETS" ]; then
  # R-51 ROUND-1 F1: THE CROSS-CHECK IS REPEATED HERE, AT THE CONSUMPTION
  # POINT, because the one at the assignment site above guards a DOOR and this
  # guards the INVARIANT. MEASURED, not anticipated: the round-1 reviewer added
  # a second assignment on the humanInteraction=false branch -- four words --
  # and reached this targeted re-plan with $PARTIAL=0, the exact state R-51
  # forbids, with every suite in the tree still green. A guard that must be
  # REMEMBERED at each future assignment site is the same single point of
  # failure R-51 was filed to remove, just moved to a new place.
  # UNREACHABLE TODAY, and said so rather than left looking covered: there is
  # one assignment site and it already tests $PARTIAL. What pins it is
  # CASE 37 in tests/test_m07_up.sh, which drives the CI branch with a seeded
  # targets file and fails the moment that branch starts targeting.
  # MEASURED, and recorded as equivalent rather than as coverage: deleting THIS
  # block alone leaves the suite green, because today's single assignment site
  # already tests $PARTIAL. Opening the second door is caught with the block
  # (the refusal fires) and caught without it (that case asserts on the apply
  # argv, so it sees the -target either way), so
  # what is unproven is only the belt beside the braces. ~/.claude-bg/r51_mut4.log.
  if [ "$PARTIAL" -ne 1 ]; then
    echo "up: FAILED — a targeted apply was prepared, but this run was not" >&2
    echo "  given --partial, so nothing in it chose those targets." >&2
    echo "  Nothing was applied." >&2
    exit 1
  fi
  TARGET_ARGS=()
  while IFS= read -r _t; do
    [ -n "$_t" ] && TARGET_ARGS+=("-target=$_t")
  done < "$PARTIAL_TARGETS"
  # UNREACHABLE BY CONSTRUCTION, AND SAID SO RATHER THAN LEFT LOOKING COVERED
  # (round-1 F8). Mutating `-eq 0` to `-eq 99` leaves m07 green, because
  # nothing can reach it: PARTIAL_TARGETS is only set when the file is `-s`
  # (non-empty), and approve.sh refuses to write an empty one. Recorded as
  # untested-because-unreachable, per R-30, instead of counted as covered.
  # THE `[ -n "$_t" ]` FILTER ABOVE IS LOAD-BEARING TODAY, NOT FUTURE-PROOFING,
  # and this comment said the opposite until round 13 of O-08 measured it. The
  # SHIPPED approve.sh writes a blank line into the targets file whenever a
  # blank plan row is approved and at least one REAL row is REJECTED, which
  # takes a blank row plus TWO real ones answered `y y n` under --partial:
  # tests/data/approve_plan_blankrow_partial.json, and
  # tests/test_o08_golden.sh goldens the resulting tfplan.targets.
  # THIS COMMENT CITED tests/data/approve_plan_blankrow.json AND DID NOT
  # REPRODUCE (round 18 of O-08). That fixture holds ONE row, the blank one,
  # so `y` alone returns `approve: REFUSED — no items were approved` and
  # writes no targets file at all; and with a blank row plus ONE real row
  # answered `y y`, nothing is rejected, so approve.sh takes the ATOMIC
  # saved-plan path and again writes no targets file. Only a REJECTION forces
  # the --partial path that writes the file. Measured: `cat -A tfplan.targets`
  # prints `$` then `module.network.azurerm_virtual_network.vnet$`.
  # The MECHANISM is unchanged: the renderer's `-` placeholder plus
  # `IFS=$'\t' read` collapsing consecutive tabs leaves `_addr` empty, and the
  # feed appends ""+NL. Without this filter the argv gains a bare `-target=`.
  # The same dropped qualifier was in R-50's row in
  # reviewer-agent-first-synthesis-items-tracker.md and is corrected there
  # too; tests/test_o08_golden.sh had it right. Three copies, two wrong --
  # R-30's grep-for-it rule, and the reason this now cites a fixture that a
  # test actually runs rather than a shape someone measured once by hand.
  # (The mechanism sentence sat ORPHANED below this paragraph for one round,
  # starting lowercase with its subject lost in the insert -- R19-F11.) What remains genuinely
  # unreachable is the `-eq 0` branch below, because approve.sh's
  # APPROVED_COUNT filters blanks and is non-zero on every path that writes the
  # file, so at least one NON-EMPTY line always survives the filter.
  if [ "${#TARGET_ARGS[@]}" -eq 0 ]; then
    echo "up: FAILED — --partial produced no targets; refusing to apply." >&2
    echo "  an empty -target list does NOT mean 'apply nothing' to terraform." >&2
    exit 1
  fi
  echo "up: PARTIAL APPLY (PRD R-9 — exceptional, and logged because of it):"
  printf '  %s\n' "${TARGET_ARGS[@]}"
  echo "up: the reviewed plan is NOT used — terraform and tofu both IGNORE"
  echo "  -target when given a saved plan, which would apply the skipped items"
  echo "  too. Re-planning from configuration instead; the U5 targeting caveat"
  echo "  applies, and the re-plan is gated before anything is applied."
  # THE TARGETS FILE GOES NOW, THE SAVED PLAN DOES NOT. R-51's guard refuses a
  # targets file without --partial, so leaving one behind after an abort turns
  # the operator's next plain `task up` into a confusing refusal. The reviewed
  # plan is different: if the gate or the confirmation below stops this run,
  # nothing has been applied and that plan is still exactly what it was, so
  # consuming it here would destroy something the operator may still want.
  rm -f "$PARTIAL_TARGETS" 2>/dev/null
  # `-var input_file=` IS REQUIRED HERE AND NOWHERE ELSE IN THIS SCRIPT
  # (round-1 F1, HIGH). The normal path applies a SAVED plan, which already has
  # the variables baked in; this path re-plans from configuration and so needs
  # the operator's input file. Omitting it was SILENT, not an error:
  # variables.tf defaults `input_file` to inputs/input.example.yaml, which
  # EXISTS -- so `INPUT=inputs/prod.yaml task up -- --partial` reviewed prod
  # rows and would then have applied the EXAMPLE config against prod state.
  # plan.sh, destroy.sh, refresh.sh, up_level.sh and retain.sh all pass it;
  # this was the one that did not. The `env:` note on `task destroy` in
  # Taskfile.yml records the same defect class for a sibling task.
  # ---- 1. PLAN TO A FILE (R-46) --------------------------------------------
  PARTIAL_PLAN="${PLAN_OUT}.partial"
  rm -f "$PARTIAL_PLAN" 2>/dev/null
  echo "up: $IAC plan -input=false -var input_file=$INPUT ${TARGET_ARGS[*]} -out=$PARTIAL_PLAN"
  "$IAC" plan -input=false -var "input_file=$INPUT" "${TARGET_ARGS[@]}" -out="$PARTIAL_PLAN"
  PLAN_RC=$?
  if [ "$PLAN_RC" -ne 0 ]; then
    echo "up: FAILED — the targeted re-plan exited $PLAN_RC (see above)." >&2
    echo "  Nothing was applied. The reviewed plan is still here; re-run" >&2
    echo "  'task up' to apply it whole, or fix the error and try again." >&2
    rm -f "$PARTIAL_PLAN" 2>/dev/null
    exit 1
  fi
  # FAIL CLOSED ON A PLAN THAT IS NOT THERE. `plan -out=` writes nothing on a
  # full disk or a read-only directory and can still exit 0, and `show -json`
  # on a missing file is a DIFFERENT error with a misleading message. This
  # could not happen before R-46 because this path had no plan file at all,
  # which is exactly why it has to be proven now.
  if [ ! -s "$PARTIAL_PLAN" ]; then
    echo "up: FAILED — the targeted re-plan exited 0 but wrote no plan file" >&2
    echo "  ($PARTIAL_PLAN). There is nothing to gate or apply, and 'nothing" >&2
    echo "  to apply' is not the same as 'nothing to do'. Nothing was applied." >&2
    exit 1
  fi

  # ---- 2. GATE THE FILE THAT WILL ACTUALLY BE APPLIED ----------------------
  # The whole point of R-46. Same reader, same rules, same U8 gate as the
  # reviewed plan got -- run against the document that is about to be applied
  # rather than against the one that was reviewed and then discarded.
  if ! PARTIAL_JSON="$(read_plan_json "$PARTIAL_PLAN")"; then
    rm -f "$PARTIAL_PLAN" 2>/dev/null
    exit 1
  fi
  if ! destroy_gate "$PARTIAL_JSON"; then
    rm -f "$PARTIAL_PLAN" 2>/dev/null
    exit 1
  fi

  # ---- 3. THE QUESTION TERRAFORM USED TO ASK -------------------------------
  # Applying a saved plan is non-interactive by construction, so without this
  # the operator's last chance to say no disappears with the switch to a plan
  # file. U8 covers destroys; this covers everything else the re-plan may have
  # picked up -- an update to a resource nobody walked, a create from drift.
  # The HUMAN test is belt beside braces and says so: --partial is already
  # refused outright under humanInteraction:false, above, so there is no path
  # that reaches here with it false. Kept because the cost of being wrong
  # about that is an unattended apply of an unreviewed plan.
  if [ "$HUMAN" = "true" ]; then
    if [ ! -t 0 ]; then
      echo "up: FAILED — the re-planned set needs confirmation and stdin is" >&2
      echo "  not a terminal, so there is nobody to ask. Nothing was applied." >&2
      rm -f "$PARTIAL_PLAN" 2>/dev/null
      exit 1
    fi
    printf 'up: apply this re-planned set? [y/N] '
    IFS= read -r PARTIAL_ANSWER || PARTIAL_ANSWER=""
    case "$PARTIAL_ANSWER" in
      y|Y|yes|YES|Yes) : ;;
      *)
        echo "up: STOPPED — nothing was applied." >&2
        echo "  the reviewed plan is still here: re-run 'task up' to apply it" >&2
        echo "  whole, or 'task plan' to start again." >&2
        rm -f "$PARTIAL_PLAN" 2>/dev/null
        exit 1 ;;
    esac
  fi

  # ---- 4. APPLY THE GATED FILE --------------------------------------------
  # NO -target here, and that is the point: the targets shaped the PLAN, and
  # what is applied is the plan they shaped. The saved plan is consumed only
  # now, because every exit above left it untouched and still useful.
  consume_plan || true
  echo "up: $IAC apply -input=false $PARTIAL_PLAN"
  "$IAC" apply -input=false "$PARTIAL_PLAN"
  APPLY_RC=$?
  # Consumed whether the apply succeeded or failed, for the reason
  # `consume_plan` gives about the reviewed plan: a partial apply has moved
  # state, so re-applying this file would apply a plan that no longer matches.
  rm -f "$PARTIAL_PLAN" 2>/dev/null
  if [ "$APPLY_RC" -ne 0 ]; then
    echo "up: FAILED — $IAC apply exited $APPLY_RC (see the output above)." >&2
    exit 1
  fi
  echo "up: partial apply complete. State has moved, so the old plan was"
  echo "  discarded: re-run 'task plan' before the next apply."
  echo "  next: task output   (terraform output -json -> report)"
  exit 0
fi

echo "up: $IAC apply -input=false $PLAN_OUT"
# NOT captured: a long apply must stream, and the operator watching it is the
# point. No -auto-approve — see the header.
# `-input=false` for the same reason scripts/plan.sh passes it: a saved plan
# removes variable prompts but NOT backend or credential ones, and an
# un-answerable prompt hangs a pipeline until it times out.
"$IAC" apply -input=false "$PLAN_OUT"
APPLY_RC=$?

consume_plan || true

if [ "$APPLY_RC" -ne 0 ]; then
  echo "up: FAILED — $IAC apply exited $APPLY_RC (see the output above)." >&2
  echo "  the saved plan was consumed; re-run 'task plan' before trying again." >&2
  exit 1
fi

echo "up: apply complete. The saved plan was consumed."
echo "  next: task output   (terraform output -json -> report)"
