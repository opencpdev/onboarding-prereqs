#!/usr/bin/env bash
# =============================================================================
# tests/test_n01_readme.sh — the README's zero→plan quickstart (N-01, R-6).
#
# WHY A DOCS ITEM HAS A TEST SUITE AT ALL. N-01's acceptance is "operator can go
# zero→plan", and the only way that claim rots is silently: a task gets renamed,
# a tool becomes required, a step is added to the pipeline, and the README keeps
# reading plausibly. This file's whole job is to DERIVE what the README should
# say from the tree and fail when the two disagree.
#
# This README has gone stale repeatedly in recorded history: it advertised
# shipped tasks as "not yet implemented", it omitted most of the task set, and
# the first rewrite reproduced three of those omissions inside the very sentence
# documenting them. (No total is quoted — an earlier version of this comment
# said "three times", which was estimated rather than derived and was
# copy-pasted into the README as well. The incidents are named; counting them
# is what went wrong.) Nothing caught any of it, because nothing was looking.
#
# WHAT IS DERIVED, AND FROM WHICH IDIOM — stated narrowly on purpose. An
# earlier header claimed "EVERY EXPECTATION IS DERIVED" and that required tools
# "come from the `command -v` guards", and review proved the claim false by
# deleting four of the table's rows while this suite stayed green: the
# derivation read two idioms, not every guard. It now reads five, each named
# here, and the claim is bounded by that list rather than generalised:
#   * the task set — top-level keys under `tasks:` in `Taskfile.yml`;
#   * the seven level names — the `up:<name>` tasks, minus `up:incremental`;
#   * hard-required tools — five failure idioms in `scripts/`: the
#     `FAILED — <tool> is not on PATH` string, the `for _bin in ...` loop
#     lists, the `neither terraform nor tofu` pair, `preflight.sh`'s
#     `add "<tool>" "missing" "<tool> not on PATH"` report rows, and the Go
#     toolchain's own message;
#   * OPTIONAL tools — the `SKIPPED — not on PATH` idiom, which exits 0 and so
#     is NOT a prerequisite in the same sense;
#   * the pipeline order — PRD §13's own `CI job = task ...` line.
# A guard phrased in a sixth idiom is still invisible to this suite. That is a
# known bound, written here rather than implied away.
#
# CASES: 1-5 — see the banners below.
# =============================================================================
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$SELF_DIR" || exit 2

pass=0
fail=0
check() {
  local desc="$1" result="$2"
  if [ "$result" -eq 0 ]; then echo "PASS: $desc"; pass=$((pass + 1))
  else echo "FAIL: $desc"; fail=$((fail + 1)); fi
}
die() { echo "FATAL: $*" >&2; exit 99; }

[ -r README.md ] || die "README.md is missing"
README="$(cat README.md)"
has() { [[ $1 == *"$2"* ]]; }

# SECTIONS, not the whole file. Every assertion below that checks for a CLAIM
# reads the section that is supposed to make it. The first version of this
# suite matched the whole README, and a mutation battery showed three
# assertions passing on unrelated mentions elsewhere in the file: dropping
# `opa` from the Prerequisites table still left "OPA/Rego" in the task list;
# removing the `(R-6)` citation still left "R-6 records" in prose; and
# `local` matched "local backend" anywhere. That is the witness pinning that a
# WORD appears rather than that a CLAIM is made.
#
# TWO DEFECTS REVIEW FOUND IN THE FIRST VERSION OF THIS FUNCTION, both of which
# made CASE 4 vacuous on N-01's own named subject:
#   * `${README#*$1}` strips only up to the marker, so the REST OF THE HEADING
#     LINE stayed inside the slice — and the heading is
#     "### Step 3, explained — the backend chicken-and-egg (R-6)", which
#     contains both strings CASE 4 was asserting. Deleting the entire R-6
#     explanation left the suite green. The slice now drops the remainder of
#     the heading line, so only the BODY is examined.
#   * `${README#*$1}` is a NO-OP when the marker is absent, so the emptiness
#     guard could never fire on a missing heading: the slice silently became
#     the whole README. Both markers are now checked for existence explicitly.
_section() {   # _section <start-heading> <end-heading>
  local start="$1" end="$2" body
  [[ $README == *"$start"* ]] || die "README.md has no section starting '$start'"
  body="${README#*"$start"}"
  body="${body#*$'\n'}"     # drop the rest of the heading LINE, not just the marker
  [[ $body == *"$end"* ]] || die "README.md has no '$end' after '$start'"
  printf '%s' "${body%%"$end"*}"
}
# The bootstrap heading is matched WITHOUT a step number. It used to read
# "### Step 3, explained", and reordering the quickstart to fix the path made
# that marker stale inside the same change — a self-describing number in a
# marker is the same defect as one in a comment.
_BS_HEADING='### The backend chicken-and-egg'
PREREQ="$(_section '## Prerequisites' '## Quickstart')"    || exit 99
QUICKSTART="$(_section '## Quickstart' "$_BS_HEADING")" || exit 99
BOOTSTRAP="$(_section "$_BS_HEADING" '## The task set')" || exit 99
[ -n "$PREREQ" ]    || die "the Prerequisites slice is empty"
[ -n "$QUICKSTART" ] || die "the Quickstart slice is empty"
[ -n "$BOOTSTRAP" ] || die "the bootstrap-explanation slice is empty"
# BOUNDED ON BOTH SIDES. A slice that silently grew to the whole README would
# satisfy every assertion below for the wrong reason, so each one is checked
# for a string that belongs to a DIFFERENT section and must not be in it.
has "$BOOTSTRAP" '## Prerequisites' && die "the bootstrap slice leaked into Prerequisites"
has "$PREREQ" "$_BS_HEADING" && die "the Prerequisites slice leaked past Quickstart"
has "$QUICKSTART" '## The task set' && die "the Quickstart slice leaked past the bootstrap section"

# ---- derive the task set from the Taskfile ---------------------------------
# Top-level keys under `tasks:` are the task names. Read with awk rather than
# yq so this suite runs on the minimal PATH the other suites use.
TASKS="$(awk '
  /^tasks:/      { inb = 1; next }
  inb && /^[^ ]/ { inb = 0 }
  inb && /^  [a-zA-Z][a-zA-Z0-9:_-]*:/ {
    name = $1; sub(/:$/, "", name); print name
  }
' Taskfile.yml | sort -u)"
[ -n "$TASKS" ] || die "derived no task names from Taskfile.yml — the parser is wrong"

# The LEVEL tasks the README's `task up:<level>` placeholder legitimately
# stands for. DERIVED, because the first version exempted `up:*` wholesale —
# which silently covered `up:incremental` too, a task the placeholder does NOT
# represent. Review proved it: deleting the `task up:incremental` line from the
# README left the suite green, blind to precisely the omission class the
# README's own history cites.
LEVELS="$(printf '%s\n' "$TASKS" | grep '^up:' | grep -vx 'up:incremental')"
[ -n "$LEVELS" ] || die "derived no up:<level> tasks — the exemption would be vacuous"
grep -qx 'up:incremental' <<< "$LEVELS" \
  && die "up:incremental is in the level exemption; it is not a level"

# ---- derive hard-required vs OPTIONAL tools from the scripts' own guards ---
# A tool the gates refuse to run without is a prerequisite an operator must be
# told about BEFORE they start, which is the whole point of zero→plan.
# DERIVED FROM FAILURE SEMANTICS, not from `command -v`. Corrections, each
# found by measurement rather than reading:
#   * `command -v` alone MISSED `yamllint` and `cue`, because lint.sh checks
#     them through a loop variable (`for _bin in yamllint cue`), so the literal
#     names never appear on a `command -v` line;
#   * it wrongly INCLUDED `timeout`, whose absence only WARNS — test.sh runs
#     the suites unbounded and carries on;
#   * reading only those two idioms MISSED `terraform`/`tofu` (guarded by the
#     "neither terraform nor tofu" phrasing), `az` and `yq` (guarded inside
#     preflight's report rows rather than by an exit), and `go`. Review deleted
#     four table rows and this suite stayed green. Hence the five idioms.
HARD_TOOLS="$( {
    grep -hoE 'FAILED — [a-z0-9_]+ is not on PATH' scripts/*.sh \
      | sed 's/FAILED — //; s/ is not on PATH//'
    grep -hoE 'for _bin in [a-z0-9_ ]+' scripts/*.sh \
      | sed 's/for _bin in //' | tr ' ' '\n'
    # the iac pair: one guard, two acceptable binaries
    grep -hqE 'FAILED — neither terraform nor tofu is on PATH' scripts/*.sh \
      && printf 'terraform\ntofu\n'
    # preflight's report rows. Filtered on a DETAIL of the form "<tool> not on
    # PATH", which is what makes the row a tool check: the `iac` row's detail
    # is "neither terraform nor tofu on PATH" (covered above) and the `input`,
    # `subscription*` and `provider-init` rows are config checks, not tools.
    grep -hoE 'add "[a-z0-9-]+" "missing" "[a-z0-9-]+ not on PATH' scripts/preflight.sh \
      | sed -E 's/.*"missing" "([a-z0-9-]+) not on PATH.*/\1/'
    # the Go toolchain. CONDITIONALLY fatal: `install` exits 1 when a terratest
    # go.mod exists without go, and `test:integration` exits 1 when
    # `*_test.go` files exist without go. Neither condition holds in this tree
    # today, so `go` is a prerequisite for running Terratest rather than for
    # zero→plan — which is why the table carries it with that qualifier.
    #
    # MEASURED WRONG ONCE, in the very change that added this comment: the
    # first version required the literal "go.mod" to appear in
    # test_integration.sh, which gates on `*_test.go` instead. `go` therefore
    # never entered this set, deleting the table's go row stayed GREEN, and
    # the header comment above claimed this idiom was read while it was not.
    # Matched now on the fatal MESSAGE, which is where the semantics lives.
    grep -hqE "FAILED — .*(Go toolchain|Go tests are present).*not on PATH" scripts/*.sh \
      && printf 'go\n'
  } 2>/dev/null | grep -v '^$' | sort -u )"
[ -n "$HARD_TOOLS" ] || die "derived no required tools from scripts/ — the greps are wrong"

# A tool whose absence SKIPS the gate and exits 0 is NOT a hard prerequisite,
# and a table that calls it one is wrong in the direction that wastes an
# operator's time. `validate` does exactly this for tflint.
OPT_TOOLS="$(grep -hoE '\[[0-9]/[0-9]\] [a-z0-9_-]+ SKIPPED — not on PATH' scripts/*.sh \
             | sed -E 's/.*\] ([a-z0-9_-]+) SKIPPED.*/\1/' | sort -u)"
[ -n "$OPT_TOOLS" ] || die "derived no optional tools — the SKIPPED idiom moved"

# ---- derive the pipeline order from the PRD, not from this file ------------
# PRD §13 states the sequence as a literal command line. Reading it here means
# a change to the PRD's pipeline fails this suite rather than silently
# disagreeing with the README.
PRD_FILE="../prd-and-tracker-files/terraform/PRD.md"
[ -r "$PRD_FILE" ] || die "cannot read $PRD_FILE to derive the pipeline order"
PIPELINE="$(grep -ohE 'CI job = `task [a-z: ]+`' "$PRD_FILE" | sed -n '1p' \
            | sed -E 's/^CI job = `task //; s/`$//' | tr ' ' '\n' | grep -v '^$')"
[ -n "$PIPELINE" ] || die "derived no pipeline order from $PRD_FILE — the PRD's phrasing moved"

# ---- the Quickstart's command sequence, in order ---------------------------
# Commands sit at line start inside the fenced block, so the order they appear
# in IS the order the operator runs them.
QS_SEQ="$(printf '%s\n' "$QUICKSTART" | grep -oE '^task [a-z:<>][a-zA-Z0-9:<>_ -]*' \
          | sed 's/^task //' | tr ' ' '\n' | grep -v '^$')"
[ -n "$QS_SEQ" ] || die "found no 'task ...' commands in the Quickstart — the grep is wrong"
_qs_pos() { printf '%s\n' "$QS_SEQ" | grep -nxF "$1" | sed -n '1p' | cut -d: -f1; }

# =============================================================================
# CASE 1 — every task the README names really exists.
# =============================================================================
# The failure mode this catches is the one that actually happened: the list
# drifts from the Taskfile and nobody notices. Read the README's own `task X`
# mentions and resolve each against the derived set.
_unknown=""
while IFS= read -r _t; do
  [ -n "$_t" ] || continue
  # `task up:<level>` is a documented placeholder for the real level tasks.
  [ "$_t" = "up:<level>" ] && continue
  grep -qx -- "$_t" <<< "$TASKS" || _unknown="$_unknown $_t"
done <<< "$(grep -oE '^task [a-zA-Z][a-zA-Z0-9:_<>-]*' README.md | sed 's/^task //' | sort -u)"
[ -z "$_unknown" ] \
  && check "every task the README names exists in the Taskfile" 0 \
  || { echo "   unknown tasks:$_unknown"; check "every task the README names exists in the Taskfile" 1; }

# =============================================================================
# CASE 2 — the README names every task the Taskfile defines.
# =============================================================================
# The mirror of CASE 1, and the half that caught nothing for three rewrites:
# omissions are invisible to a reader, who cannot miss what is not there.
_missing=""
while IFS= read -r _t; do
  [ -n "$_t" ] || continue
  # Exempt ONLY the derived level names — see LEVELS above for why `up:*` is
  # the wrong exemption.
  grep -qx -- "$_t" <<< "$LEVELS" && continue
  has "$README" "task $_t" || _missing="$_missing $_t"
done <<< "$TASKS"
[ -z "$_missing" ] \
  && check "and the README names every task the Taskfile defines" 0 \
  || { echo "   undocumented tasks:$_missing"; check "and the README names every task the Taskfile defines" 1; }
# The exemption is only legitimate if the placeholder it stands on is present.
has "$README" 'task up:<level>' \
  && check "and the up:<level> placeholder the exemption relies on is there" 0 \
  || check "and the up:<level> placeholder the exemption relies on is there" 1

# =============================================================================
# CASE 3 — PREREQUISITES: every tool the gates refuse to run without.
# =============================================================================
# `scripts/preflight.sh` checks terraform/tofu, az and jq/yq only — it does NOT
# check opa, cue, yamllint or python3, which `task lint`, `task test` and
# `task policy` all hard-require. An operator following a zero→plan guide hits
# those as a late failure, which is exactly what a prerequisites section is for.
#
# WHAT IS PINNED IS THE ROW, NOT THE WORD. An earlier version asked only
# whether the tool's NAME appeared anywhere in the section, and a battery
# mutation that renamed the `opa` row's name cell to `xxx` SURVIVED it — the
# word "opa" still stood in the row's Needed-by and Install cells, so a table
# that no longer had a row for opa still read as documented.
_row_of() {   # _row_of <tool> -> "<needed-by cell>|<install cell>", or "" if no row
  printf '%s\n' "$PREREQ" | awk -F'|' -v t="\`$1\`" '
    NF >= 5 && index($2, t) { print $3 "|" $4; found = 1; exit }
    END { if (!found) print "" }'
}
_undoc=""; _noinstall=""
while IFS= read -r _tool; do
  [ -n "$_tool" ] || continue
  _r="$(_row_of "$_tool")"
  if [ -z "$_r" ]; then _undoc="$_undoc $_tool"; continue; fi
  case "${_r#*|}" in
    *[![:space:]]*) : ;;                     # a real install cell
    *) _noinstall="$_noinstall $_tool" ;;    # row exists, install cell blank
  esac
done <<< "$HARD_TOOLS"
[ -z "$_undoc" ] \
  && check "the README names every tool the gates hard-require" 0 \
  || { echo "   undocumented prerequisites:$_undoc"; check "the README names every tool the gates hard-require" 1; }
[ -z "$_noinstall" ] \
  && check "and every such row says how to install it" 0 \
  || { echo "   rows with no install command:$_noinstall"; check "and every such row says how to install it" 1; }

# A tool whose absence merely SKIPS a gate must not be presented as mandatory.
# `validate` skips tflint and exits 0, but the table listed it flatly as
# "Needed by: validate" under a preamble saying each gate "refuses to run
# without theirs" — sending an operator to install something they do not need.
_optbad=""
while IFS= read -r _tool; do
  [ -n "$_tool" ] || continue
  _r="$(_row_of "$_tool")"
  if [ -z "$_r" ]; then _optbad="$_optbad $_tool(no-row)"; continue; fi
  has "$_r" "optional" || _optbad="$_optbad $_tool(not-marked)"
done <<< "$OPT_TOOLS"
[ -z "$_optbad" ] \
  && check "and a tool whose absence only SKIPS a gate is marked optional" 0 \
  || { echo "   optional-tool rows wrong:$_optbad"; check "and a tool whose absence only SKIPS a gate is marked optional" 1; }

# AND THE OTHER DIRECTION. "optional" is a defined term in the section's
# preamble, so calling a HARD-required tool optional is the more misleading
# error of the two — an operator skips a tool their gate refuses to run
# without. Review proved the one-directional version green after appending
# "optional" to the `opa` row. `go` is exempt and says so in its own row: its
# guards are conditional (no terratest sources, no go.mod in this tree), which
# is why the row reads "optional Go deps".
_falsely_opt=""
while IFS= read -r _tool; do
  [ -n "$_tool" ] || continue
  grep -qx -- "$_tool" <<< "$OPT_TOOLS" && continue
  [ "$_tool" = "go" ] && continue
  _r="$(_row_of "$_tool")"; [ -n "$_r" ] || continue
  has "$_r" "optional" && _falsely_opt="$_falsely_opt $_tool"
done <<< "$HARD_TOOLS"
[ -z "$_falsely_opt" ] \
  && check "and no hard-required tool is labelled optional" 0 \
  || { echo "   falsely optional:$_falsely_opt"; check "and no hard-required tool is labelled optional" 1; }

# ---- the gate labels the table cites --------------------------------------
# "`lint` gate [1/3]" is an enumerative claim about a script's output, and
# review showed renumbering it stayed green. Each cited label is resolved
# against the script that prints it.
_badlabel=""
while IFS= read -r _tool; do
  [ -n "$_tool" ] || continue
  _r="$(_row_of "$_tool")"; [ -n "$_r" ] || continue
  while IFS= read -r _lab; do
    [ -n "$_lab" ] || continue
    grep -qF "$_lab $_tool" scripts/*.sh 2>/dev/null \
      || _badlabel="$_badlabel $_tool$_lab"
  done <<< "$(printf '%s\n' "${_r%%|*}" | grep -oE '\[[0-9]+/[0-9]+\]')"
done <<< "$HARD_TOOLS
$OPT_TOOLS"
[ -z "$_badlabel" ] \
  && check "and every gate label the table cites is the one the script prints" 0 \
  || { echo "   labels no script prints:$_badlabel"; check "and every gate label the table cites is the one the script prints" 1; }

# ---- the preamble must name the tools preflight actually checks ------------
# It used to say "checks the first four", a POSITIONAL claim that a reordered
# row silently falsifies. The preamble now names them, and this derives the
# set from preflight itself so the naming cannot drift either.
PREFLIGHT_TOOLS="$( {
    grep -hoE 'add "[a-z0-9-]+" "missing" "[a-z0-9-]+ not on PATH' scripts/preflight.sh \
      | sed -E 's/.*"missing" "([a-z0-9-]+) not on PATH.*/\1/'
    grep -hq 'add "iac" "missing"' scripts/preflight.sh && printf 'terraform\ntofu\n'
  } 2>/dev/null | grep -v '^$' | sort -u )"
[ -n "$PREFLIGHT_TOOLS" ] || die "derived no preflight tools — the report-row idiom moved"
# READ THE PREAMBLE, NOT THE SECTION. Scoped after a mutation dropping `az`
# from the prose SURVIVED: the section also contains the table, whose own `az`
# row satisfied the match. Same defect shape as the row-versus-word one above,
# one level in — so the slice stops at the table header.
PREAMBLE="${PREREQ%%| Tool |*}"
[ -n "$PREAMBLE" ] || die "could not slice the Prerequisites preamble"
[ "$PREAMBLE" != "$PREREQ" ] || die "the preamble slice kept the table — the header moved"
_unnamed=""
while IFS= read -r _tool; do
  [ -n "$_tool" ] || continue
  has "$PREAMBLE" "\`$_tool\`" || _unnamed="$_unnamed $_tool"
done <<< "$PREFLIGHT_TOOLS"
[ -z "$_unnamed" ] \
  && check "and the preamble names every tool preflight checks" 0 \
  || { echo "   preflight tools the preamble omits:$_unnamed"; check "and the preamble names every tool preflight checks" 1; }

# The "Needed by" column was entirely unasserted: review renamed a cell to
# `nonexistent-task` and the suite stayed green. Every task named in it must
# be a real task.
_badneed=""
while IFS= read -r _tool; do
  [ -n "$_tool" ] || continue
  _r="$(_row_of "$_tool")"; [ -n "$_r" ] || continue
  while IFS= read -r _nt; do
    [ -n "$_nt" ] || continue
    [ "$_nt" = "up:<level>" ] && continue
    grep -qx -- "$_nt" <<< "$TASKS" || _badneed="$_badneed $_tool:$_nt"
  done <<< "$(printf '%s\n' "${_r%%|*}" | grep -oE '`[a-zA-Z][a-zA-Z0-9:_<>-]*`' | tr -d '`' | sort -u)"
done <<< "$HARD_TOOLS
$OPT_TOOLS"
[ -z "$_badneed" ] \
  && check "and every task its Needed-by column names is a real task" 0 \
  || { echo "   bogus Needed-by entries:$_badneed"; check "and every task its Needed-by column names is a real task" 1; }

has "$README" "## Prerequisites" \
  && check "and there is a Prerequisites section to put them in" 0 \
  || check "and there is a Prerequisites section to put them in" 1

# =============================================================================
# CASE 4 — the BACKEND BOOTSTRAP chicken-and-egg (R-6), the row's named subject.
# =============================================================================
# PRD §12: "the azurerm backend's storage account + container must exist before
# `terraform init`; bootstrap with the `local` backend first or the
# `backend:bootstrap` task — chicken-and-egg to document (R-6)." The README
# mentioned the task in passing and never explained why it exists, which is the
# one thing an operator hits before they can init at all.
#
# ASSERTED ON THE BODY, AND ON SUBSTANCE. Every assertion here used to be
# satisfiable by the section's own HEADING (see _section above): review deleted
# the whole explanation and the suite stayed green. These now name things only
# an actual explanation contains.
has "$README" "backend:bootstrap" \
  && check "the README names the bootstrap task" 0 \
  || check "the README names the bootstrap task" 1
has "$BOOTSTRAP" "chicken" \
  && check "and explains the chicken-and-egg it solves" 0 \
  || check "and explains the chicken-and-egg it solves" 1
# THE ORDERING CONSTRAINT IS THE WHOLE POINT: the account must exist BEFORE
# init. A section that never says so has not explained R-6.
has "$BOOTSTRAP" "before" && has "$BOOTSTRAP" "init" \
  && check "and states the ordering constraint (the account precedes init)" 0 \
  || check "and states the ordering constraint (the account precedes init)" 1
# ... and HOW it is resolved, which is a plain-CLI storage account create.
has "$BOOTSTRAP" "az storage account create" \
  && check "and names the plain-CLI call that resolves it" 0 \
  || check "and names the plain-CLI call that resolves it" 1
has "$BOOTSTRAP" "R-6" \
  && check "and cites R-6, so the reason is traceable to the PRD" 0 \
  || check "and cites R-6, so the reason is traceable to the PRD" 1
has "$BOOTSTRAP" "no-op" \
  && check "and says the task is a no-op on the local backend" 0 \
  || check "and says the task is a no-op on the local backend" 1
has "$BOOTSTRAP" "local" \
  && check "and names that backend" 0 \
  || check "and names that backend" 1

# =============================================================================
# CASE 5 — the ORDERED "zero to plan" path, which is N-01's actual acceptance.
# The banner uses the ASCII spelling deliberately: it is the one README.md
# actually carries and the only one this case accepts (see the binding below).
# =============================================================================
# "operator can go zero→plan" is an ORDER claim, not a set claim: bootstrap
# before init, gates before plan, policy AFTER plan (it reads the saved plan
# and fails without one). Order is derived from PRD §13's own CI job line.
# Asserted against the WHOLE README, because the framing lives in the
# `## Quickstart — zero to plan` heading and _section deliberately strips the
# heading line from the slice. This was written as an `if` over two `has`
# calls and is now ONE BOUND PATTERN (R-70). An earlier version of this comment
# also claimed the assertion had once been a `has A || has B && check` chain
# that "went red while the README said exactly the right thing"; the round-1
# review of R-70 falsified that twice over -- `check()` above returns 0 on both
# of its branches, so such a chain would have been correct here, and the
# assertion's first appearance in git already carries the `if` form. A history
# that did not happen is deleted rather than softened. What was real:
#   * a disjunction of two `has` calls is unattributable to either operand, so
#     negative_only.py classified NEITHER spelling and no gate watched whether
#     the README frames this path at all;
#   * one pattern is read as a single positive.
# THE ARROW SPELLING IS DELETED, NOT KEPT (R-70). The alternation read
# `zero to plan` or else the arrow form, and a single-branch mutation measured
# the arrow branch DEAD: breaking only the ASCII spelling turns this assertion
# RED, which can only happen if the arrow form matches nothing. A branch that
# cannot be the matcher is a place for a typo to hide, which is why R-67
# deleted one in tests/test_n09_guide.sh and R-69 another in
# tests/test_validate.sh. One live pattern is both exact and readable; if the
# heading is ever reworded to the arrow form, this goes red and a human looks,
# which is the right outcome rather than a silent pass.
P_N01_ZERO_PLAN='zero to plan'
if grep -qE "$P_N01_ZERO_PLAN" <<< "$README"; then
  check "the README frames a zero-to-plan path" 0
else
  check "the README frames a zero-to-plan path" 1
fi

_order_bad=""; _prev=""; _prev_pos=0
while IFS= read -r _stage; do
  [ -n "$_stage" ] || continue
  _p="$(_qs_pos "$_stage")"
  if [ -z "$_p" ]; then _order_bad="$_order_bad missing:$_stage"; continue; fi
  if [ "$_p" -lt "$_prev_pos" ]; then _order_bad="$_order_bad $_prev>$_stage"; fi
  _prev="$_stage"; _prev_pos="$_p"
done <<< "$PIPELINE"
[ -z "$_order_bad" ] \
  && check "and the Quickstart runs PRD §13's stages in the PRD's own order" 0 \
  || { echo "   order problems:$_order_bad"; check "and the Quickstart runs PRD §13's stages in the PRD's own order" 1; }

# `policy` reads the SAVED plan (scripts/policy.sh refuses without one), so a
# quickstart that runs it before `plan` is red at that step for every operator.
# Review reproduced exactly that: the documented gate line ran policy first.
_pol="$(_qs_pos policy)"; _pln="$(_qs_pos plan)"
if [ -n "$_pol" ] && [ -n "$_pln" ] && [ "$_pol" -gt "$_pln" ]; then
  check "and runs 'policy' AFTER 'plan', which is the only order that works" 0
else
  echo "   policy at '${_pol:-absent}', plan at '${_pln:-absent}'"
  check "and runs 'policy' AFTER 'plan', which is the only order that works" 1
fi

# R-6's other half: the storage account must precede init.
_bs="$(_qs_pos 'backend:bootstrap')"; _ini="$(_qs_pos init)"
if [ -n "$_bs" ] && [ -n "$_ini" ] && [ "$_bs" -lt "$_ini" ]; then
  check "and bootstraps the backend BEFORE init (R-6)" 0
else
  echo "   bootstrap at '${_bs:-absent}', init at '${_ini:-absent}'"
  check "and bootstraps the backend BEFORE init (R-6)" 1
fi

# THE INPUT FILE THE TASKS ACTUALLY READ. The Taskfile defaults INPUT to the
# shipped example; the Quickstart tells the operator to create a DIFFERENT
# file. Unless the Quickstart also points the tasks at it, every subsequent
# step reads the example — an operator who follows the steps literally
# bootstraps, inits, plans and policy-checks the shipped placeholder config
# while believing they planned their own. Review reproduced this.
TF_INPUT_DEFAULT="$(grep -oE "INPUT: '\{\{\.INPUT \| default \"[^\"]+\"\}\}'" Taskfile.yml \
                    | sed -E 's/.*default "([^"]+)".*/\1/' | sed -n '1p')"
[ -n "$TF_INPUT_DEFAULT" ] || die "could not derive the Taskfile's INPUT default"
_QS_CP="$(printf '%s\n' "$QUICKSTART" \
           | grep -oE '^cp [^ ]+ inputs/[A-Za-z0-9_.-]+' | sed -n '1p')"
QS_SRC="$(printf '%s' "$_QS_CP" | awk '{print $2}')"
QS_INPUT="$(printf '%s' "$_QS_CP" | awk '{print $3}')"
if [ -z "$QS_INPUT" ] || [ "$QS_INPUT" = "$TF_INPUT_DEFAULT" ]; then
  # Nothing to reconcile: the operator edits the file the tasks already read.
  check "and the input the Quickstart creates is the one the tasks read" 0
# THE EXPORT FORM IS THE CLAIM, NOT THE STRING `INPUT=`. Review measured that
# a BARE `INPUT=inputs/input.yaml` line does NOT reach `{{.INPUT}}` — only an
# exported variable or a `INPUT=<path> task <name>` prefix does — and that the
# first version of this assertion accepted the bare form, so it would have
# ratified a silent return of the very defect it was written for.
elif has "$QUICKSTART" "export INPUT=$QS_INPUT" \
  || has "$QUICKSTART" "INPUT=$QS_INPUT task"; then
  check "and the input the Quickstart creates is the one the tasks read" 0
else
  echo "   Quickstart creates '$QS_INPUT' but tasks default to '$TF_INPUT_DEFAULT'"
  echo "   and it never EXPORTS INPUT=$QS_INPUT (a bare assignment does not reach the Taskfile)"
  check "and the input the Quickstart creates is the one the tasks read" 1
fi
# The cp SOURCE was unasserted: only the destination was read, so a quickstart
# copying from a nonexistent path stayed green. Not hypothetical — this item's
# own source path moved between review rounds.
if [ -n "$QS_SRC" ] && [ -r "$QS_SRC" ]; then
  check "and the file the Quickstart copies FROM actually exists" 0
else
  echo "   cp source '${QS_SRC:-<none found>}' is not readable from the project root"
  check "and the file the Quickstart copies FROM actually exists" 1
fi

echo
echo "test_n01_readme: $pass passed, $fail failed"
[ "$fail" -eq 0 ] || exit 1
