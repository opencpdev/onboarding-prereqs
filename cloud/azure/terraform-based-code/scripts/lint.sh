#!/usr/bin/env bash
# =============================================================================
# scripts/lint.sh — the `lint` task (M-12, PRD §14 T6, Tracker B-11).
#
# THREE INDEPENDENT GATES. The first two are over the INPUT FILE and are not
# interchangeable; the third is over this repo's own text:
#   * yamllint  — YAML hygiene: syntax, indentation, trailing space, line
#                 length. Knows nothing about what the keys MEAN.
#   * cue vet   — structure and types against inputs/schema.cue: required
#                 keys, wrong types, malformed blocks. Knows nothing about
#                 style.
#   * check_refs — this repo's OWN text: tests/check_refs.py fails on a comment
#                 citing a check/run/fixture that does not exist, and on a
#                 markdown table row whose cell count disagrees with its
#                 header. Nothing to do with the input file; it is here because
#                 it is the other cheap, credential-free gate and pre-commit
#                 runs it beside these two.
# A file can pass either of the first two and fail the other, which is why both
# run. (This header said "THREE INDEPENDENT GATES" and then listed two — the
# third was added to the code without being added to its own description.)
#
# ALL THREE GATES RUN EVEN WHEN AN EARLIER GATE FAILS. Stopping at the first
# failure would hide the second, and an operator fixing one message at a time
# round-trips through CI for each. The exit status is non-zero if ANY of the
# three failed.
#
# "GATE" IS THE LOAD-BEARING WORD, and every short formulation of this rule has
# been false: "all three run" unqualified; "tools and files exit, configs carry
# on" (false of `python3`, which carries on); "shared preconditions exit,
# single-gate ones carry on" (false of the SCHEMA, and of `yamllint`/`cue`).
#
# There is no exit-site census in this file, and no line numbers: the exit
# paths are NAMED below and the two `grep` recipes derive both lists. The
# sentence that used to explain this at length was itself the SIXTH version of
# a claim that had been wrong five times, and it quoted every one of those
# wrong figures while announcing that none was quoted. Deleted.
#
# SCOPED TO PRECONDITIONS — because the numerals in the OLD, unscoped version
# were wrong
# twice. ("AND NO NUMERALS" used to be part of this heading and was false of
# the list beneath it, which names two `exit 2` sites and five `CUE_RC=1`
# ones — both figures correct, and the second ADDED to close an omission the
# same paragraph faults its predecessor for, without re-grepping the heading.)
# NO PREDICTIVE RULE IS OFFERED either: three were tried and all three
# were false. What follows is the list of PRECONDITION checks only, which is
# what the principle is about; it is NOT a census of every exit or every status
# assignment in this file, and the previous version implied it was ("the
# enumeration IS the rule") while omitting two `exit 2` sites, gate [2/3]'s
# five `CUE_RC=1` sites and gate [3/3]'s `--selftest` one.
#   PRECONDITIONS THAT EXIT — positional arguments; the INPUT file missing; the
#     SCHEMA missing; `yamllint` or `cue` not on PATH. TWO MORE EXIT 2 before
#     any of that runs — an unresolvable project directory, and a failing `cd`
#     into it — and they are named here rather than folded into a parenthetical,
#     which is how the second of them went unlisted.
#   PRECONDITIONS THAT SET A STATUS AND CARRY ON —
#     gate [1/3]'s: `.yamllint` missing, or not live (its rule probes, both
#       sides of the line-length bound, and the rot-proofing);
#     gate [2/3]'s: the schema not declaring a required section, a hollow
#       section, a hollow field, and either attribution failing — the five
#       `CUE_RC=1` sites, which the previous version of this list omitted
#       ENTIRELY while the paragraph above it faulted its predecessor for
#       omitting exactly those;
#     gate [3/3]'s: `tests/check_refs.py` missing, `python3` missing, the
#       `--selftest` probe failing, and check_refs itself failing.
#   The `_RC=1` recipe is the authority for which sites these bullets map onto.
#   The sentence that used to sit here quoted a figure AND claimed "no count is
#   quoted anywhere here on purpose", in a block that then quoted two. Deleted
#   rather than reworded — three censuses of these sites have disagreed, so any
#   number written beside the recipe is a liability.
# DERIVE both, rather than trusting this list:
#   grep -n 'exit [0-9]' scripts/lint.sh
#   grep -nE '^ *[A-Z]+_RC=1$' scripts/lint.sh   # ANCHORED: assignments only.
#                                               # The unanchored form also
#                                               # matches the prose above, which
#                                               # is why this one is anchored.
# No total is quoted for that recipe, and no count of the forms that get it
# wrong either. The parenthetical that used to sit here claimed the unanchored
# form "also matches this comment and three others"; no grep form made that
# true. Its replacement then quoted the two unanchored totals — and WRITING
# THOSE TWO LINES ADDED TWO MORE `_RC=1` OCCURRENCES, staling one of them
# inside its own edit, which is exactly what the sentence itself warned about.
# The shape is the whole point and it needs no arithmetic: the unanchored forms
# also match the prose in this header, which is why the recipe is anchored.
#
# MEASURED: with `python3` off PATH, gates [1/3] and [2/3] run to completion and
# the verdict then names check_refs; rc 1.
#
# THE THREE FAILED FORMULATIONS, kept because each one read as checkable and
# was not: (1) unqualified "all three run even when an earlier one fails" —
# contradicted by every exit above; (2) "a missing TOOL or FILE exits, configs
# carry on" — `python3` is a tool that carries on; (3) "a precondition SHARED
# by several gates exits, one owned by a SINGLE gate disables that gate" —
# `$SCHEMA` is read by gate [2/3] alone and exits, and `yamllint` and `cue` are
# each one gate's alone and exit. The supporting clause of (3) even contained
# its own counter-example ("[2/3] reads the schema").
#
# The nearest TRUE generalisation, offered as description and not as a test:
# an absent TOOL or an absent INPUT/SCHEMA makes the run meaningless — there is
# nothing to lint or nothing to lint it with — while a present-but-DEGRADED
# config or checker disables only its own gate. Check the enumeration, not the
# sentence.
#
# THIS DELIBERATELY DIFFERS FROM `scripts/validate.sh` (M-04), which exits on
# the first failing stage. An earlier version of this comment cited validate.sh
# as precedent for running on; that was simply false — it returns at fmt and
# never reaches validate or tflint. The difference is defensible rather than
# accidental: validate's stages are SEQUENTIAL (tflint on a tree that does not
# parse tells you nothing), while lint's two gates are INDEPENDENT views of the
# same file and both results are meaningful whatever the other did.
#
# WHAT THIS IS NOT. Business rules — CIDR overlaps, cross-level coherence — are
# `validation.tf`'s preconditions, not lint's (PRD §9). Semantic guardrails on
# the PLAN are `task policy` (D-05). This task is the cheap, fast gate that runs
# before either, and it needs no Azure credentials and no terraform state.
#
# Usage: bash scripts/lint.sh     (INPUT=inputs/your.yaml to override)
# =============================================================================
set -uo pipefail

if [ "$#" -gt 0 ]; then
  echo "lint: FAILED — this task takes no positional arguments, but got: $*" >&2
  echo "  set the input with: INPUT=inputs/your.yaml task lint" >&2
  exit 1
fi

_src_dir="${BASH_SOURCE[0]%/*}"
[ "$_src_dir" = "${BASH_SOURCE[0]}" ] && _src_dir="."
PROJECT_DIR="$(cd "$_src_dir/.." && pwd)" || {
  echo "lint: cannot resolve the project directory from '${BASH_SOURCE[0]}'" >&2
  exit 2
}
# `|| exit 2` IS UNFALSIFIABLE AND RECORDED AS SUCH. MEASURED: removing it
# leaves the suite at 232/0, because no fixture can make a `cd` into a
# directory this script just resolved fail. The header above names this guard
# explicitly, so the record was drawing attention to something nothing could
# falsify — kept because a `cd` that fails and is not caught runs every gate
# against the WRONG TREE, which is the worst failure this task could have.
cd "$PROJECT_DIR" || exit 2

INPUT="${INPUT:-inputs/input.example.yaml}"
SCHEMA="inputs/schema.cue"

# ---- preconditions ----------------------------------------------------------
if [ ! -f "$INPUT" ]; then
  echo "lint: FAILED — the input file \"$INPUT\" does not exist." >&2
  echo "  pass another with: INPUT=inputs/your.yaml task lint" >&2
  exit 1
fi
if [ ! -f "$SCHEMA" ]; then
  echo "lint: FAILED — the CUE schema \"$SCHEMA\" is missing, so the input" >&2
  echo "  cannot be validated for structure or types." >&2
  echo "  It is Tracker B-11's deliverable. Restore it before re-running." >&2
  exit 1
fi
# THE LINTERS THEMSELVES. Checked up front and NOT skipped when absent: a lint
# task that goes green because the linter is not installed reports a guarantee
# nobody checked. `task validate` skips tflint loudly because the Tracker row
# calls tflint optional; neither of these is optional (PRD §14 T6).
_missing=0
for _bin in yamllint cue; do
  if ! command -v "$_bin" >/dev/null 2>&1; then
    echo "lint: FAILED — $_bin is not on PATH." >&2
    case "$_bin" in
      yamllint) echo "  install it: pipx install yamllint   (or: pip install --user yamllint)" >&2 ;;
      cue)      echo "  install it: go install cuelang.org/go/cmd/cue@latest" >&2 ;;
    esac
    _missing=1
  fi
done
[ "$_missing" -eq 0 ] || exit 1

# ---- [1/3] yamllint ---------------------------------------------------------
# The config is this repo's (.yamllint, B-11): style rules tuned for these
# files, notably a long line-length because the shipped inputs carry inline
# documentation. Passing it explicitly means the result does not depend on
# which directory the task was started from.
YL_RC=0
# A MISSING CONFIG IS A FAILURE, not a fallback to yamllint's defaults. This
# used to fall through to a bare `yamllint "$INPUT"`, and one script over
# `scripts/validate.sh` makes a missing `.tflint.hcl` a hard failure for the
# reason tests/test_validate.sh states in its own assertion: "never silently
# lints with default rules ... the failure is attributed to the missing CONFIG,
# not to lint issues". Two scripts, one rule — and the operator-facing cost of
# the fallback is concrete: MEASURED, `yamllint inputs/input.example.yaml`
# without this repo's config reports 30 problems (the shipped inputs carry
# inline documentation past the 80-char default), so a missing repo config was
# reported as 30 defects in the operator's file. THIRTY, not the 32 an earlier
# version of this comment carried in four places: that figure came from
# `| wc -l`, which also counts the filename header line and the trailing blank.
# Counting LINES is not counting PROBLEMS — the same substitution as counting
# FILES for contributors, which this repo has now made three times.
if [ ! -f ".yamllint" ]; then
  echo "lint: FAILED — .yamllint is missing from $PROJECT_DIR." >&2
  echo "  It is this repo's yamllint config (B-11) and the rules gate [1/3]" >&2
  echo "  applies are ITS rules, not yamllint's defaults — notably a longer" >&2
  echo "  line-length, because the shipped inputs carry inline documentation." >&2
  echo "  Linting with the defaults instead would report the input file as" >&2
  echo "  broken when it is the CONFIG that is missing. Restore .yamllint." >&2
  # SAME REASON as the probe below: gate [1/3]'s failure must not suppress the
  # other two gates' findings.
  YL_RC=1
fi

# AND THE CONFIG HAS TO CONSTRAIN THE RULES THIS GATE CLAIMS TO APPLY — shape
# SEVENTEEN, which is shape THIRTEEN verbatim on the other tool. The first
# version probed ONE rule (`trailing-spaces`) and let its liveness stand for
# the whole ruleset. MEASURED: a `.yamllint` reduced to
# `rules: {trailing-spaces: enable}` passes that probe and gate [1/3] then
# exits 0 on a document the real config rejects with seven findings. The
# failure text below asserts the gate applies "ITS rules ... notably a longer
# line-length", which one rule's liveness establishes for no rule but itself.
# "ONE FIELD'S LIVENESS CANNOT STAND FOR TWELVE" was written in this file about
# the schema; the same sentence applies here and this probe had no bound at all.
#
# A DECLARED LIST, for the same reason REQUIRED_SECTIONS is declared: deriving
# the rules from `.yamllint` would let a gutted config probe only what survived.
# Each row is `<printf format>@@<rule name>`, and each rejection must be
# ATTRIBUTABLE — rc != 0 AND the diagnostic naming that rule — because "some
# non-zero exit" is how shape eleven got in.
#
# ERROR-LEVEL RULES ONLY, and that is derived rather than assumed: `truthy` is
# configured here (allowed-values) but is WARNING level, so `a: yes` exits 0
# naming the rule — MEASURED. A warning-level rule cannot fail this gate, so
# requiring rc != 0 for it would fail on a correct config. It is therefore
# deliberately NOT probed, and the fact that `truthy` cannot fail `lint` is a
# property of B-11's config, not of this task.
#
# THE BOUND, STATED, because the previous version had none: this proves the
# four named rules are live. It does NOT prove every rule in `extends: default`
# is, and it does not prove the OTHER configured rules (`comments`, `braces`,
# and the two deliberate `disable`s) behave as configured.
YAMLLINT_RULE_PROBES="probe: 1   \n@@trailing-spaces
a: 1\na: 2\n@@key-duplicates
a :  1\n@@colons"

# ROT-PROOFING, the same shape the schema probe carries: the default ruleset is
# where three of these four rules come from, so if `.yamllint` stops extending
# it they vanish and their probes would fail for a reason this gate would
# mis-report. Read with a builtin, no grep.
_yl_extends=0
_yl_names_linelength=0
if [ "$YL_RC" -eq 0 ]; then
  while IFS= read -r _l || [ -n "$_l" ]; do
    case "$_l" in
      # ONE ALTERNATIVE. The second was `"extends: "*default*`, which no
      # fixture reaches (deleting it left the suite green) AND which is a
      # genuine loosening: `extends: my-defaults` would be certified as
      # extending yamllint's `default` ruleset while the three rules this check
      # vouches for are absent. Same two-expressions shape that `policy.sh`'s
      # `deny` regex was closed by DELETING, so this one is deleted too rather
      # than fixtured — the wide form has no legitimate use here.
      "extends: default"*) _yl_extends=1 ;;
      *line-length*) _yl_names_linelength=1 ;;
    esac
  done < ".yamllint"
  if [ "$_yl_extends" -ne 1 ]; then
    echo "lint: FAILED — .yamllint does not 'extends: default', so the rules" >&2
    echo "  gate [1/3] relies on (trailing-spaces, key-duplicates, colons) are" >&2
    echo "  not in force and the probes below cannot establish them." >&2
    YL_RC=1
  fi
  if [ "$_yl_names_linelength" -ne 1 ]; then
    echo "lint: FAILED — .yamllint does not configure line-length, which this" >&2
    echo "  repo's inputs depend on (they carry inline documentation past" >&2
    echo "  yamllint's 80-char default; B-11 sets max 220)." >&2
    YL_RC=1
  fi
fi

# ---- the per-rule liveness probes ------------------------------------------
_yl_dead=""
_yl_unattributed=""
_yl_first_msg=""
# THE LONG-LINE PROBE IS A ROW IN THE TABLE, NOT A SECOND COPY OF THE LOOP.
# It had its own rc check and its own attribution check, duplicating the loop's
# — and the two masked each other: mutating the LOOP's attribution check left
# the suite green because the line-length copy still accumulated the same
# finding. That is the dead-`deny`-regex shape (two expressions, either able to
# answer for the other) reproduced in this file. One check, one witness.
# The row is built here because 230 characters cannot be written as a literal
# table row without wrapping, and `printf '%b'` would not expand it.
# EXACTLY 230 CHARACTERS, truncated. The loop overshoots to 233, and review
# MEASURED that maxima of 229, 230, 231 and 232 all pass BOTH sides — so the
# interval the two probes actually pinned was [200, 233), not the [200, 230)
# stated one round earlier. Truncating makes the stated bound the true one:
# at max 230 a 230-character line is not "too long", so the reject side fails
# and the mutation is caught.
_ll_long="k: "
while [ "${#_ll_long}" -lt 230 ]; do _ll_long="${_ll_long}xxxxxxxxxx"; done
_ll_long="${_ll_long:0:230}"
# WITH A TRAILING NEWLINE, like every other row — AND RECORDED AS AN EQUIVALENT
# MUTANT, not as a tested guard. It is here for hygiene: a probe document should
# be well-formed YAML, and `new-line-at-end-of-file` is not a finding this gate
# has any business provoking.
#
# It changes NOTHING observable at the real tool, which is why it is recorded
# rather than counted. MEASURED twice on yamllint 1.38.0: a 230-char line with
# no final newline reports BOTH `line-length` AND the newline error, so this
# gate's attribution test still matches `line-length` and the probe still
# counts; and the whole task, run end to end against the real tools on a tree
# copy with this newline deleted, gives `lint: OK`, rc 0.
#
# An earlier round claimed the opposite ("at max >= 230 the newline becomes the
# ONLY finding") and bought a CAUGHT verdict for it by making the STUB report
# that error exclusively — a shape the tool does not produce. That is the
# fiction this suite refuses elsewhere (probe A's file half is recorded as an
# equivalent mutant on exactly that reasoning), and holding both positions at
# once was two dispositions for one situation. The stub is additive now and
# this axis is a recorded survivor.
YAMLLINT_RULE_PROBES="$YAMLLINT_RULE_PROBES
$_ll_long\n@@line-length"
if [ "$YL_RC" -eq 0 ]; then
  while IFS= read -r _row || [ -n "$_row" ]; do
    # UNFALSIFIABLE AND RECORDED: no declared row is empty, so this never fires
    # — MEASURED, removing it leaves the suite green. Kept because the table is
    # read with a here-doc, which yields an empty trailing row the moment a
    # future edit leaves a blank line in it.
    [ -n "$_row" ] || continue
    _doc="${_row%%@@*}"
    _rule="${_row##*@@}"
    # `-c .yamllint` HERE, and the suite reads it back per probe. Asserting
    # only that the string appears SOMEWHERE in the call log was satisfied by
    # the accept-side probe below, so pointing this loop at another config
    # survived — the same "somewhere in the log" weakness the policy task's
    # own suite fixed for `--data policy` (matching the flag, not the word).
    # Written without a bare CASE token on purpose: check_refs reads one as a
    # citation and cannot resolve it from a non-suite file, which it just
    # proved by rejecting the first version of this comment.
    _out="$(printf '%b' "$_doc" | yamllint -c .yamllint - 2>&1)"
    _rc=$?
    if [ "$_rc" -eq 0 ]; then
      _yl_dead="$_yl_dead $_rule"
      continue
    fi
    case "$_out" in
      *"($_rule)"*) : ;;
      *) _yl_unattributed="$_yl_unattributed $_rule"
         [ -n "$_yl_first_msg" ] || _yl_first_msg="$_rule: $_out" ;;
    esac
  done <<EOF
$YAMLLINT_RULE_PROBES
EOF

  # LINE-LENGTH IS PROBED ON BOTH SIDES, because its claim is a NUMBER and not
  # merely "enabled": a config that set max 80 would reject the 230-character
  # row above exactly as one that set 220 does, so rejection alone cannot
  # establish the bound the failure text names. A 200-character line must
  # therefore be ACCEPTED. MEASURED on yamllint 1.38.0 against the real config:
  # 233 > 220 rejected naming line-length; 200 accepted. The shipped input's
  # longest line is 195. The REJECT side is the table row; this is the accept
  # side, and it is the only part that cannot be expressed as a row.
  #
  # THE BOUND, STATED, as probe B's is: the two sides together pin the maximum
  # into [200, 230) — they do NOT pin it at 220. A `.yamllint` with `max: 205`
  # passes both. That is enough for what the failure text claims (the inputs'
  # longest line is 195 and yamllint's default is 80), and narrowing it further
  # would mean probing at 219/221, which pins a number this repo has no reason
  # to hold exactly. The interval is the claim; 220 is the current value.
  # FILLED WITH 'y', NOT 'x', SO THE LOG CAN TELL THE TWO PROBES APART —
  # SHAPE EIGHTEEN. The reject side became a row in YAMLLINT_RULE_PROBES and
  # the suite's witness enumerates THAT TABLE, so this probe — the one part
  # that cannot be a row — lost its witness along with its twin: pointing it
  # at `/nonexistent.yamllint` left the suite at 227/0, while against real
  # yamllint that line exits 1 and `task lint` would fail EVERY correct tree
  # with the false diagnosis below. Not an equivalent mutant; a live break.
  #
  # The shape, named: converting N-1 of N copies into a declared table makes
  # the surviving non-row copy INVISIBLE, because the table is what the witness
  # enumerates. It is the inverse of the two-copies-masking-each-other shape
  # that the table fixed one round earlier — and the comment above that fix
  # ("One check, one witness") was the sentence that was wrong: there are two
  # probes here, and there was one witness.
  _ll_ok="k: "
  while [ "${#_ll_ok}" -lt 200 ]; do _ll_ok="${_ll_ok}yyyyyyyyyy"; done
  _ll_ok="${_ll_ok:0:200}"
  if ! printf '%s\n' "$_ll_ok" | yamllint -c .yamllint - >/dev/null 2>&1; then
    echo "lint: FAILED — .yamllint REJECTS a 200-character line, so its" >&2
    echo "  line-length maximum is not the 220 this repo's inputs need." >&2
    echo "  The shipped input's longest line is 195 and carries inline" >&2
    echo "  documentation by design (B-11). Rejection of a long line alone" >&2
    echo "  cannot establish the bound, which is why this side is probed too." >&2
    YL_RC=1
  fi
fi
if [ -n "$_yl_dead" ]; then
  echo "lint: FAILED — .yamllint does not reject documents it must reject." >&2
  echo "  These rules accepted their probe, so gate [1/3] cannot fail on" >&2
  echo "  them:$_yl_dead" >&2
  echo "  A config reduced to a subset of rules leaves this gate applying that" >&2
  echo "  subset while the task reports it as this repo's style gate. One" >&2
  echo "  rule's liveness cannot stand for the ruleset." >&2
  YL_RC=1
fi
if [ -n "$_yl_unattributed" ]; then
  echo "lint: FAILED — .yamllint rejected the probe for:$_yl_unattributed" >&2
  echo "  but the diagnostic does not name that rule, so the rejection cannot" >&2
  echo "  be attributed to it. For the first of those, yamllint said:" >&2
  printf '%s\n' "$_yl_first_msg" >&2
  YL_RC=1
fi

if [ "$YL_RC" -eq 0 ]; then
  echo "lint: [1/3] yamllint $INPUT"
  yamllint -c .yamllint "$INPUT" || YL_RC=$?
fi
[ "$YL_RC" -eq 0 ] && echo "lint: [1/3] yamllint OK" \
                   || echo "lint: [1/3] yamllint FAILED (exit $YL_RC) — see above" >&2

# ---- [2/3] cue vet ----------------------------------------------------------
# RUN UNCONDITIONALLY, even when yamllint has already failed — see the header.
CUE_RC=0
# THE SCHEMA HAS TO CONSTRAIN SOMETHING. `cue vet` exits 0 against a schema
# that is `package inputs` and nothing else — and against a ZERO-BYTE file —
# whatever YAML it is handed. MEASURED both. So a truncated inputs/schema.cue
# turns this gate green while validating nothing: the lint-side twin of the
# policy-side "no policies / no deny rule / no test cases" family, and the
# reason checking `-f "$SCHEMA"` was never enough.
#
# PROBED PER SECTION, over a DECLARED list — SHAPE THIRTEEN. Rounds 6, 7 and 8
# narrowed this discriminator three times (any non-zero exit -> cites the
# schema file -> cites the file AND names `project:`), and the end state proved
# exactly one thing: that `project` is constrained. Review truncated
# inputs/schema.cue to `package inputs` plus the `project` block alone — every
# other section and every `#Def` deleted — and gate [2/3] reported OK. That is
# verbatim the file this probe exists to catch. ONE FIELD'S LIVENESS CANNOT
# STAND FOR TWELVE, and each successive fix had made the witness narrower while
# reading as if it made it stronger.
#
# THE LIST IS DECLARED, NOT DERIVED FROM THE SCHEMA, and that is the whole
# point: deriving it from inputs/schema.cue would make a truncated schema
# produce a short list and pass trivially — the probe would only ever check
# what survived. So this is the SPECIFICATION of what the schema must
# constrain, and it is rot-proofed in the other direction below (every declared
# name must actually be declared in the schema, or the probe silently tests
# nothing). Same bidirectional discipline as M-10's NOUN_TABLE.
#
# Derived from inputs/schema.cue's twelve top-level field declarations
# (`grep -E '^[a-zA-Z][a-zA-Z0-9_]*\??:'`). MEASURED: each takes a struct, so
# a STRING is a type violation every real version of the schema catches, and
# cue attributes it to that section by name (`network: conflicting values
# "wrong" and {enabled:bool,...}`). Twelve invocations, measured well under a
# second in total.
REQUIRED_SECTIONS="project backend config execution defaults network identity"
REQUIRED_SECTIONS="$REQUIRED_SECTIONS egress aks bastion access dnsResolver"

# AND ONE FIELD INSIDE EACH SECTION, because the section-level probe is one
# level shallower than it reads. I found this myself while mutation-testing the
# fix for shape thirteen, and it is the same shape again one level down:
# `network: {...}` — a declared, wide-open struct — still REJECTS a string, so
# the section probe reports it live while the section constrains nothing at all
# beyond "is a struct". MEASURED: reducing `network` to `{...}` left gate [2/3]
# reporting OK.
#
# So each section also gets a field probe: a wrong-typed value for one field
# the schema declares with a scalar type, attributed to `<section>.<field>`.
# MEASURED discriminating: `network: {enabled: "yes"}` against the real schema
# gives `network.enabled: conflicting values "yes" and bool`; against
# `network: {...}` it exits 0.
#
# The table is DECLARED for the same reason the section list is — derived from
# the schema, a hollowed section would simply contribute no row. Each row is
# `<section> <field> <wrong-literal>`, the wrong literal chosen to be a TYPE
# violation (a string where a bool is declared, a bool where a string is), and
# every field here was derived from inputs/schema.cue's own scalar declarations.
#
# THE BOUND, STATED BECAUSE IT IS REAL: this proves ONE field per section is
# typed. It does not prove the others are, so a schema that hollows out
# `network.name` while keeping `network.enabled` passes. Twelve sections x one
# field is what closes the failure mode actually observed (deletion and
# truncation); field-by-field coverage of the whole schema is a different
# exercise and belongs with B-11, whose own acceptance ("`cue vet` rejects a
# malformed fixture") review notes has no automated evidence at all.
# EACH ROW IS `<document>@@<expected error prefix>`, not `<sec>:<field>`: the
# first table assumed every probeable field sits one level under its section,
# and TWO of its twelve rows were wrong — `resourceGroup` is nested under
# `backend.azurerm` and is optional, and `create` is under `defaults.lifecycle`
# — so their probes were rejected for unrelated reasons and the gate refused
# them as unattributed. It caught my own bad derivation before it caught any
# schema defect, which is the behaviour wanted. Every row below was then
# verified against real cue: rc 1 AND an error line naming exactly that path.
SECTION_FIELD_PROBES="project: {name: true}@@project.name
backend: {type: \"nope\"}@@backend.type
config: {prefix: true}@@config.prefix
execution: {humanInteraction: \"yes\"}@@execution.humanInteraction
defaults: {lifecycle: {create: \"yes\"}}@@defaults.lifecycle.create
network: {enabled: \"yes\"}@@network.enabled
identity: {enabled: \"yes\"}@@identity.enabled
egress: {enabled: \"yes\"}@@egress.enabled
aks: {enabled: \"yes\"}@@aks.enabled
bastion: {enabled: \"yes\"}@@bastion.enabled
access: {enabled: \"yes\"}@@access.enabled
dnsResolver: {enabled: \"yes\"}@@dnsResolver.enabled"

# ROT-PROOFING, FIRST: a declared section that the schema does not declare at
# all would make its probe unfalsifiable in the silent direction — the document
# would be rejected for some OTHER reason, or (worse) accepted — so the list
# and the schema are checked against each other before anything is probed.
# Read with a builtin `while read` over the file, no grep or sed: this script
# hard-checks yamllint, cue and python3 and nothing else, and an unverified
# external here is the exact mis-diagnosis class review removed from the old
# `printf | grep -qF` form.
_declared=""
while IFS= read -r _line || [ -n "$_line" ]; do
  case "$_line" in
    [a-zA-Z]*:*)
      _name="${_line%%:*}"
      _name="${_name%\?}"
      case "$_name" in *[!a-zA-Z0-9_]*) continue ;; esac
      _declared="$_declared $_name " ;;
  esac
done < "$SCHEMA"
_missing_sections=""
for _sec in $REQUIRED_SECTIONS; do
  case "$_declared" in
    *" $_sec "*) : ;;
    *) _missing_sections="$_missing_sections $_sec" ;;
  esac
done
if [ -n "$_missing_sections" ]; then
  echo "lint: FAILED — $SCHEMA declares no top-level field for:$_missing_sections" >&2
  echo "  Each is a section this repo's inputs carry and the schema is" >&2
  echo "  expected to type (B-11). A section the schema does not declare is" >&2
  echo "  not validated at all, and its liveness probe below could not tell" >&2
  echo "  you so — the probe would be rejected for some unrelated reason." >&2
  echo "  Either restore the section in $SCHEMA, or remove it from this" >&2
  echo "  script's REQUIRED_SECTIONS if it is genuinely no longer part of the" >&2
  echo "  contract. Do not leave the two disagreeing." >&2
  CUE_RC=1
fi

# THEN THE LIVENESS PROBE, one section at a time. Each rejection must satisfy
# BOTH halves (shape eleven and shape twelve together): the diagnostic must
# name $SCHEMA — a YAML parse error does not, and accepting "some non-zero
# exit" let a malformed payload certify a zero-byte schema — AND it must carry
# an error line for THE SECTION UNDER TEST, because a constraint on any other
# field is enough to reject this document while proving nothing about this one.
#
# FED ON STDIN (`yaml: -`). An earlier version used mktemp, which is not on the
# stub PATH the suite runs this script under, so the probe came back empty and
# was SKIPPED while the suite read 125/125 — a gate that silently does nothing
# when a utility is missing, inside the fix for a gate about exactly that.
# `printf` is a builtin and `yaml: -` is cue's own stdin syntax.
_hollow_sections=""
_first_unattr_sec_msg=""
_unattributed=""
if [ -z "$_missing_sections" ]; then
  for _sec in $REQUIRED_SECTIONS; do
    _probe_out="$(printf '%s: "this should be a struct, not a string"\n' "$_sec" \
                  | cue vet "$SCHEMA" yaml: - 2>&1)"
    _probe_rc=$?
    if [ "$_probe_rc" -eq 0 ]; then
      _hollow_sections="$_hollow_sections $_sec"
      continue
    fi
    # THE FILE HALF IS DEFENCE IN DEPTH AND IS RECORDED AS AN EQUIVALENT
    # MUTANT, NOT AS TESTED. Dropping the `*"$SCHEMA"*` test while keeping the
    # per-section test leaves the suite green: every constraint error real cue
    # emits also cites the schema — probed with `project: "x"`, `project:`,
    # `{project: }` (all three cite it) and `project: [` (a parse error, which
    # carries no section line at all). A stub emitting a section error WITHOUT
    # a citation would be testing a shape the tool does not produce, which is
    # the fiction this suite warns about elsewhere. Kept because it costs
    # nothing and becomes load-bearing again the moment the payload changes.
    _attributed=0
    case "$_probe_out" in
      *"$SCHEMA"*)
        # ONE ALTERNATIVE, same measurement as probe B's above.
        case "$_probe_out" in
          "$_sec":*) _attributed=1 ;;
        esac
        ;;
    esac
    if [ "$_attributed" -ne 1 ]; then
      _unattributed="$_unattributed $_sec"
      # THE FIRST FAILING SECTION'S MESSAGE, mirroring probe B. This printed
      # `$_probe_out` after the loop — the LAST section probe's output — so a
      # schema hollowed only in an early section showed a PASSING section's
      # diagnostic under a list that did not contain it. Probe B's identical
      # defect was fixed and witnessed; this site was left, which review
      # flagged as the fix applied to one of two identical places.
      [ -n "$_first_unattr_sec_msg" ] || _first_unattr_sec_msg="$_sec: $_probe_out"
    fi
  done
fi
# ---- probe B: one FIELD inside each section ---------------------------------
_hollow_fields=""
_unattributed_fields=""
if [ -z "$_missing_sections" ]; then
  _first_unattr_msg=""
  while IFS= read -r _row || [ -n "$_row" ]; do
# UNFALSIFIABLE AND RECORDED, like its byte-identical twin in the yamllint
    # rule loop — which WAS recorded while this one was not, the
    # "fix applied to one of two identical places" shape this file calls out
    # twice. MEASURED: removing it leaves the suite green.
    [ -n "$_row" ] || continue
    _doc="${_row%%@@*}"
    _want="${_row##*@@}"
    _fprobe="$(printf '%s\n' "$_doc" | cue vet "$SCHEMA" yaml: - 2>&1)"
    _fprobe_rc=$?
    if [ "$_fprobe_rc" -eq 0 ]; then
      _hollow_fields="$_hollow_fields $_want"
      continue
    fi
    # THE FILE HALF HERE IS THE SECOND RECORDED EQUIVALENT MUTANT, for exactly
    # the reason probe A's is the first, and it is recorded because review found
    # `tracker-status.md` claiming BOTH of this pair's halves were witnessed
    # when the file half was witnessed by NEITHER fixture and appeared in NO
    # battery axis. Dropping `*"$SCHEMA"*` here leaves the suite green.
    # MEASURED on cue v0.17.1 over five documents: `network: {enabled: "yes"}`,
    # `defaults: {lifecycle: {create: "yes"}}`, `project: {name: true}` and
    # `backend: {type: "nope"}` all produce a `<path>:` error line AND cite
    # ./inputs/schema.cue; `network: {enabled: [}` produces a parse error that
    # cites NEITHER. So no real cue output carries the field path without the
    # citation, and a stub emitting one would be testing a shape the tool does
    # not produce — the same argument, on the same construction, that recorded
    # probe A's file half. Two dispositions for one construction was the defect;
    # this is the one disposition.
    _fattr=0
    case "$_fprobe" in
      *"$SCHEMA"*)
        # ONE ALTERNATIVE. The second was `*"\n$_want":*`, and it is DEAD:
        # MEASURED over five payloads against real cue v0.17.1, the error line
        # is ALWAYS the first line of output, so a mid-output match can never
        # fire — and dropping it leaves the suite at 232/0 while dropping the
        # start-anchored one gives 223/9. Same dead-alternative class this file
        # has now deleted twice (`"extends: "*default*`, and `policy.sh`'s
        # second `deny` expression), so it is deleted rather than recorded.
        case "$_fprobe" in
          "$_want":*) _fattr=1 ;;
        esac
        ;;
    esac
    if [ "$_fattr" -ne 1 ]; then
      _unattributed_fields="$_unattributed_fields $_want"
      # THE MESSAGE FOR THE FIRST FAILING ROW, not the last probe's. The first
      # version printed `$_fprobe` after the loop, so it named backend.* and
      # defaults.* as unattributed and then showed dnsResolver's message — a
      # diagnosis about a row it was not reporting.
      [ -n "$_first_unattr_msg" ] || _first_unattr_msg="$_want: $_fprobe"
    fi
  done <<EOF
$SECTION_FIELD_PROBES
EOF
fi
if [ -n "$_hollow_fields" ]; then
  # "FIELD(S)" IN THE TEXT, because this sentence used to be word-for-word
  # probe A's below. With both identical, deleting either probe's rc check left
  # the other printing the same message and the assertion stayed green —
  # measured, two surviving mutations. A diagnostic that cannot tell the
  # operator WHICH probe fired cannot tell the suite either.
  echo "lint: FAILED — $SCHEMA ACCEPTS a wrong-typed value for FIELD(S):$_hollow_fields" >&2
  echo "  Those fields are not typed, so gate [2/3] would pass whatever they" >&2
  echo "  contain. A section declared as a wide-open struct ({...}) still" >&2
  echo "  rejects a non-struct, so the section-level probe above cannot see" >&2
  echo "  this — MEASURED, which is why this second probe exists." >&2
  CUE_RC=1
fi
if [ -n "$_unattributed_fields" ]; then
  echo "lint: FAILED — $SCHEMA rejected the field probe for:$_unattributed_fields" >&2
  echo "  but not with an error naming that field, so the rejection cannot be" >&2
  echo "  attributed to the constraint under test. For the first of those," >&2
  echo "  cue said:" >&2
  printf '%s\n' "$_first_unattr_msg" >&2
  CUE_RC=1
fi
if [ -n "$_hollow_sections" ]; then
  echo "lint: FAILED — $SCHEMA ACCEPTS a wrong-typed value for SECTION(S):$_hollow_sections" >&2
  echo "  Each of those sections is declared but constrains nothing, so gate" >&2
  echo "  [2/3] would pass whatever those keys contain. A CUE struct with no" >&2
  echo "  constraints (and a truncated or zero-byte file) exits 0 on any" >&2
  echo "  input — MEASURED. The probe gives each section a STRING where the" >&2
  echo "  schema types a struct." >&2
  CUE_RC=1
fi
if [ -n "$_unattributed" ]; then
  echo "lint: FAILED — $SCHEMA rejected the probe for:$_unattributed" >&2
  echo "  but not for a reason this gate can attribute to the section being" >&2
  echo "  tested. To count, the diagnostic has to name $SCHEMA (a YAML parse" >&2
  echo "  error does not) AND carry an error line for that section (a" >&2
  echo "  constraint on some OTHER field rejects this document while proving" >&2
  echo "  nothing about this one — which is how one field's liveness came to" >&2
  echo "  stand for all twelve). For the first of those, cue said:" >&2
  printf '%s\n' "$_first_unattr_sec_msg" >&2
  CUE_RC=1
fi
echo "lint: [2/3] cue vet $SCHEMA $INPUT"
cue vet "$SCHEMA" "$INPUT" || CUE_RC=$?
[ "$CUE_RC" -eq 0 ] && echo "lint: [2/3] cue vet OK" \
                    || echo "lint: [2/3] cue vet FAILED (exit $CUE_RC) — see above" >&2

# ---- [3/3] check_refs -------------------------------------------------------
# WIRED HERE BECAUSE tracker-status.md'S M-12 ROW SAYS SO ("When building
# `lint`, add `check_refs`") — that is THIS repo's status record, not the
# read-only Tracker.md row, whose Task cell and PRD §13 both scope `lint` to
# yamllint + `cue vet`. The wider scope is a local decision, recorded there. It is the third cheap, credential-free gate over this repo's
# own text: it fails on a comment citing a `check`/`run`/fixture that does not
# exist, and on a markdown table row whose cell count disagrees with its header
# — the defect that slipped through repeated human review twice in this repo,
# and that caught two of my own edits during M-10.
#
# `new_surface.py` and `mutation_sweep.py` are deliberately NOT wired here, and
# that is the row's instruction rather than an omission: new_surface compares a
# working tree against HEAD (not a property of the input file this task lints),
# and mutation_sweep's full run is far too slow for a gate — measured between
# ~14 and ~80 minutes depending on the machine, which is why the row forbids
# quoting a single figure for it. It belongs in an on-demand task.
#
# ABSENT IS A FAILURE, not a skip, for the same reason the linters are.
CR_RC=0
if [ -f "tests/check_refs.py" ]; then
  if command -v python3 >/dev/null 2>&1; then
    # AND THIS GATE'S CHECKER HAS TO BE LIVE TOO. Review truncated
    # tests/check_refs.py to ZERO BYTES and gate [3/3] reported OK — python3
    # exits 0 on an empty file — while the summary went on claiming
    # "references and table arity check out". Verbatim the family closed for
    # [1/3] and [2/3] this round, in the gate this item added itself, and the
    # fixtures could not see it either (scratch_m12 writes a one-line stub).
    #
    # The checker already ships its own witness: `--selftest` runs 84 cases
    # over full tuples and rendered messages and prints a summary line.
    # MEASURED at 0.035s, so it is free, and a zero-byte file prints NOTHING
    # at rc 0 — the empty output is the signal, exactly as with `opa test`.
    _cr_probe="$(python3 tests/check_refs.py --selftest 2>&1)"
    _cr_probe_rc=$?
    case "$_cr_probe" in
      *"cases as expected"*) _cr_live=1 ;;
      *) _cr_live=0 ;;
    esac
    if [ "$_cr_probe_rc" -ne 0 ] || [ "$_cr_live" -ne 1 ]; then
      echo "lint: FAILED — tests/check_refs.py does not pass its own --selftest," >&2
      echo "  so gate [3/3] cannot vouch for anything it reports. A truncated or" >&2
      echo "  zero-byte checker exits 0 printing nothing, which would otherwise" >&2
      echo "  read as a clean scan. --selftest exited $_cr_probe_rc and said:" >&2
      printf '%s\n' "$_cr_probe" >&2
      CR_RC=1
    fi
    echo "lint: [3/3] python3 tests/check_refs.py"
    python3 tests/check_refs.py || CR_RC=$?
    [ "$CR_RC" -eq 0 ] && echo "lint: [3/3] check_refs OK" \
                       || echo "lint: [3/3] check_refs FAILED (exit $CR_RC) — see above" >&2
  else
    echo "lint: FAILED — python3 is not on PATH, and tests/check_refs.py needs it." >&2
    CR_RC=1
  fi
else
  echo "lint: FAILED — tests/check_refs.py is missing; reference and table-arity" >&2
  echo "  checking is part of this gate (M-12's row wires it here)." >&2
  CR_RC=1
fi

# ---- verdict ----------------------------------------------------------------
if [ "$YL_RC" -ne 0 ] || [ "$CUE_RC" -ne 0 ] || [ "$CR_RC" -ne 0 ]; then
  # NAMES THE GATE THAT FAILED. This used to print a fixed sentence about
  # yamllint and cue whatever had happened — so a check_refs-only failure
  # listed the two gates that PASSED and pointed the operator at the input
  # file for a defect in the repo's own text. Measured; that is a
  # false-diagnosis, not just untidy wording.
  _failed=""
  [ "$YL_RC"  -ne 0 ] && _failed="$_failed yamllint"
  [ "$CUE_RC" -ne 0 ] && _failed="$_failed cue-vet"
  [ "$CR_RC"  -ne 0 ] && _failed="$_failed check_refs"
  echo "lint: FAILED —$_failed rejected this tree." >&2
  [ "$YL_RC"  -ne 0 ] && echo "  yamllint checks STYLE in $INPUT." >&2
  [ "$CUE_RC" -ne 0 ] && echo "  cue vet checks STRUCTURE and TYPES against $SCHEMA." >&2
  [ "$CR_RC"  -ne 0 ] && echo "  check_refs checks this REPO's own comments and markdown tables —" >&2
  [ "$CR_RC"  -ne 0 ] && echo "  nothing to do with $INPUT." >&2
  # ONLY WHEN BOTH FAILED. This line used to print on any failure, so a
  # yamllint-only failure advised fixing "both messages" with `cue vet OK` on
  # the screen directly above it.
  if [ "$YL_RC" -ne 0 ] && [ "$CUE_RC" -ne 0 ]; then
    echo "  BOTH input-file gates failed; both messages above are real." >&2
  fi
  exit 1
fi
echo "lint: OK — $INPUT passes yamllint and cue vet; references and table arity check out."
