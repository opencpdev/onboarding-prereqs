#!/usr/bin/env bash
# =============================================================================
# tests/test_r45_shell_surface.sh — `new_surface.py` must derive an R-30
# mutation list for a SHELL item, not only for a `.tf` one (R-45).
#
# THE DEFECT, MEASURED RATHER THAN SUPPOSED. CLAUDE.md's hard rule is "derive
# the mutation list from the DIFF, never from memory", and `new_surface.py` is
# the tool that rule points at. It scanned `.tf` only. O-04 added
# `scripts/approve.sh` — several hundred lines of decision logic — and the tool
# printed "no new falsifiable surface", so the list fell back to the one thing
# the rule forbids: hand enumeration from memory. That fallback then missed two
# live decision points which the adversarial review found by its own sweep:
#
#   * the `SHOW_RC` guard — one `if` whose condition is TWO independent clauses
#     joined by `||`, of which only one was ever exercised; and
#   * the create-before-destroy branch, `["create","delete"]`, which lives in an
#     `elif` INSIDE the embedded jq program rather than in shell at all, and
#     whose own comment claimed it was handled.
#
# Both are reachable, and both left the suite green. So this suite pins three
# things, and the second is the one that matters:
#
#   1. a shell diff produces a list at all;
#   2. that list SPLITS A COMPOUND CONDITION INTO ITS CLAUSES, in shell
#      (`&&`, `||`) and in embedded jq (`and`, `or`) alike — a single item for
#      `[ a ] || [ b ]` is precisely the granularity at which the SHOW_RC miss
#      happened, and an item you cannot mutate independently is not on the list
#      in any sense that matters;
#   3. the list stays SMALL enough to work through — comments are not decision
#      points, and `tests/*.sh` is deliberately out of scope (scanning the
#      suites would bury a production item's list under the branches of the
#      tests that check it).
#
# WHY CASE 4 EXISTS. It mutates the SCANNER in a copy, in both directions, and
# requires the earlier cases' subjects to react: they must vanish when the
# scanner emits nothing, and reappear when it emits one item per added line.
#
# This banner used to claim that every assertion here would pass against a tool
# emitting one item per line, which is why CASE 4 was needed at all. R-59 built
# that strawman and ran the suite against it: the claim is FALSE, and the
# clause-splitting and noise-discipline assertions go red against it unaided.
# The sentence was never measured, it was reasoned — the direction prose always
# goes, and the second instance of it in this suite's lineage after R-57
# measured the same false sentence in its own banner. What CASE 4 actually buys
# is the OTHER direction, which nothing else here covers: that the three items
# CASES 1-3 name by hand disappear when the scanner stops working, and that
# they do so by the scanner emitting an empty list rather than a traceback.
#
# CASES: 1-7 — see the banners below; check_refs.py asserts the banners equal
# this declared set, and tests/check_refs.py's DECLARING_SUITES must name this
# file or the declaration is refused rather than honoured.
# =============================================================================
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

pass=0
fail=0
check() {
  local desc="$1" result="$2"
  if [ "$result" -eq 0 ]; then echo "PASS: $desc"; pass=$((pass + 1))
  else echo "FAIL: $desc"; fail=$((fail + 1)); fi
}
die() { echo "FATAL: $*" >&2; exit 99; }

NS="$SELF_DIR/tests/new_surface.py"
[ -r "$NS" ] || die "new_surface.py is missing: $NS"
command -v python3 >/dev/null 2>&1 || die "python3 is not on PATH"
command -v git >/dev/null 2>&1 || die "git is not on PATH"

# O-04's own commit — the measured instance in R-45's row. It is committed
# history, so a missing object is a broken checkout, not a reason to skip: a
# suite that quietly passes when its subject is absent is the fail-open this
# repo keeps closing.
O04="8acd31d"
git -C "$SELF_DIR" cat-file -e "$O04^{commit}" 2>/dev/null \
  || die "commit $O04 (O-04, which added scripts/approve.sh) is not in this checkout"

# Run the tool under test, optionally a mutated copy, against a repo.
#   ns_run <tool.py> <repo-dir> <rev...>
ns_run() {
  local tool="$1" repo="$2"; shift 2
  ( cd "$repo" && python3 "$tool" "$@" 2>&1 )
}

# -----------------------------------------------------------------------------
# A SUBJECT AND ITS RUN, NAMED ONCE -- R-64's clause (a).
#
# R-63 bound each subject's PATTERN once, which closed one axis and left the
# other open: `grep -q "$P_SHOW_RC" "$MUT_O04"` and its control
# `grep -q "$P_SHOW_RC" "$CTL_O04"` still named their outputs separately, so
# pointing the first at "$MUT_SAMPLE" -- a different run, which naturally does
# not contain the string -- left this suite fully green. Review measured that
# on two pre-existing assertions and on one R-64 had just added.
#
# So the pairing is DERIVED here rather than written twice: each helper runs the
# real tool and the mutated copies over the SAME repo and the SAME revisions,
# and asserts both directions from those. Repointing means changing the repo or
# the revisions in one call, which moves every half of the pairing together --
# and then the POSITIVE half fails, because the real run of some other diff does
# not emit this subject either.
# -----------------------------------------------------------------------------

# falsifiable <subject> <label> <repo> <rev> <rev>
#   The subject must be EMITTED by the real run, ABSENT once the scanner is
#   neutered, and PRESENT again when the scanner emits everything.
falsifiable() {
  local subj="$1" label="$2" repo="$3" r1="$4" r2="$5"
  local real="$WORK/fp_real.$RANDOM" mut="$WORK/fp_mut.$RANDOM" ctl="$WORK/fp_ctl.$RANDOM"
  ns_run "$NS"      "$repo" "$r1" "$r2" > "$real"
  ns_run "$MUTANT"  "$repo" "$r1" "$r2" > "$mut"
  ns_run "$CONTROL" "$repo" "$r1" "$r2" > "$ctl"

  grep -qF "$subj" "$real" \
    && check "$label: the real run EMITS it" 0 \
    || check "$label: the real run EMITS it" 1

  grep -qF "$subj" "$mut" \
    && check "$label: and with the scanner neutered it DISAPPEARS" 1 \
    || check "$label: and with the scanner neutered it DISAPPEARS" 0

  grep -qF "$subj" "$ctl" \
    && check "$label: and a scanner emitting everything brings it back, so that absence is measured" 0 \
    || check "$label: and a scanner emitting everything brings it back, so that absence is measured" 1
}

# suppressed <subject> <label> <repo> <rev> <rev> <tool-that-must-emit-it>
#   The mirror image, for what the tool must NEVER list: absent from the real
#   run, and PRESENT in the named copy, which is what makes the absence a
#   measurement rather than a string nothing produces.
suppressed() {
  local subj="$1" label="$2" repo="$3" r1="$4" r2="$5" tool="$6"
  local real="$WORK/sp_real.$RANDOM" emit="$WORK/sp_emit.$RANDOM"
  ns_run "$NS"    "$repo" "$r1" "$r2" > "$real"
  ns_run "$tool"  "$repo" "$r1" "$r2" > "$emit"

  grep -qF "$subj" "$real" \
    && { echo "   it reached the real list:"
         grep -m1 -F "$subj" "$real" | sed 's/^/     /'
         check "$label: the real run does NOT emit it" 1; } \
    || check "$label: the real run does NOT emit it" 0

  grep -qF "$subj" "$emit" \
    && check "$label: and the copy that should emit it DOES, so that absence is measured" 0 \
    || check "$label: and the copy that should emit it DOES, so that absence is measured" 1
}

O04_OUT="$WORK/o04.out"
ns_run "$NS" "$SELF_DIR" "$O04~1" "$O04" > "$O04_OUT"

# -----------------------------------------------------------------------------
# A sandbox repo, so the synthetic cases exercise the real `git diff` path the
# tool uses rather than a hand-fed string. Identity is set per-invocation and
# locally: this must never adopt the operator's git identity.
# -----------------------------------------------------------------------------
SANDBOX="$WORK/sandbox"
mkdir -p "$SANDBOX/scripts" "$SANDBOX/tests"
git -C "$SANDBOX" init -q
git -C "$SANDBOX" config user.email "r45@test.invalid"
git -C "$SANDBOX" config user.name  "r45 suite"
echo "base" > "$SANDBOX/README.md"
git -C "$SANDBOX" add -A
git -C "$SANDBOX" -c commit.gpgsign=false commit -qm base

# One synthetic script carrying one instance of every shape this suite claims
# the tool reads, and several it claims the tool IGNORES.
cat > "$SANDBOX/scripts/sample.sh" <<'SAMPLE_EOF'
#!/usr/bin/env bash
set -euo pipefail
# A comment with a close paren that looks like a case arm) and a ${VAR:-default}
# and the word elif, none of which are decision points.
OUT="$(some_tool --json)"; OUT_RC=$?
if [ "$OUT_RC" -ne 0 ] || [ -z "$OUT" ]; then
  echo "sample: FAILED" >&2
  exit 3
fi
case "${MODE:-plain}" in
  fancy) echo fancy ;;
  *)     echo plain ;;
esac
printf '%s' "$OUT" | jq -r '
  if   (.a? != null) and (.b? != null) then "both"
  elif (.a? != null) then "a"
  else "neither" end'
# The two shapes measured as FALSE case arms before the arm became
# state-gated: a jq `end)` closing a quoted program, and a function
# definition. Both end in `)` and neither is a decision point.
if printf '%s' "$OUT" | jq -e '
      (type == "object")
      and (if has("k") then true else false end)
      end)' >/dev/null 2>&1; then
  echo "shaped"
fi
helper() {
  echo helping
}
exit 0
SAMPLE_EOF
# A suite file, which must NOT be scanned, carrying a condition that would be
# unmistakable in the output if it ever were.
cat > "$SANDBOX/tests/test_sample.sh" <<'SUITE_EOF'
#!/usr/bin/env bash
if [ "$R45_SUITE_SENTINEL" -ne 0 ]; then echo no; fi
SUITE_EOF
git -C "$SANDBOX" add -A
git -C "$SANDBOX" -c commit.gpgsign=false commit -qm "add sample"

SAMPLE_OUT="$WORK/sample.out"
ns_run "$NS" "$SANDBOX" "HEAD~1" "HEAD" > "$SAMPLE_OUT"

# -----------------------------------------------------------------------------
# THE CASE-4 SUBJECTS, NAMED ONCE FOR THE WHOLE FILE.
# No GREP in this file spells one of these literally -- the fixture that must
# carry the text, the prose and the check descriptions still do -- so the
# disappearance assertion in CASE 4, the control that proves that assertion
# can go RED, and the POSITIVE assertions in CASES 2, 3 and 6 all match the
# SAME string. R-59 added the
# control to this file but spelled every subject TWICE, once per side -- typo
# only the three MUT-side copies, leave the CTL-side ones alone, and this suite
# stayed fully green, because a disappearance assertion passes against any
# output that fails to contain its string and a misspelled string is never
# contained. The control went on gating the spelling it kept, not the one the
# assertion used.
#
# Binding is only half the fix. R-60 measured the half-closed shape in the
# python copy of this suite: bound but used by CASE 4 ALONE, a subject may be
# any string the everything-mutant happens to emit -- a comment line will do,
# since that mutant emits every added line -- and both halves stay green while
# measuring nothing the tool derives. So the positives below use these same
# names, and a subject the scanner does not really emit reddens there.
# -----------------------------------------------------------------------------
# THE ITEM'S OWN TEXT, not the bare name. Bound as `SHOW_RC` this subject
# was satisfied by the tool's ADVICE line -- which names the SHOW_RC guard
# as the worked example for every clause item it prints -- so CASE 2's
# positive passed whenever the list held ANY clause, guard or no guard.
# MEASURED on O-04's real output: of the lines carrying `SHOW_RC`, all but
# one are that advice. R-64's pairing surfaced it by pointing the same
# subject at a diff that contains no such guard and watching it pass.
P_SHOW_RC='[ "$SHOW_RC" -ne 0 ]'
P_JQ_BRANCH='index("create")'
P_RC_CLAUSE='OUT_RC'

# The fourth subject, added in R-63's round 1 and for the same reason as the
# other three. The negative assertion below -- neither neutered output may
# say the surface was UNDERIVABLE -- was itself tied to nothing: this wording
# is the tool's, and nothing in this repo required the tool to ever print it.
# Review measured that appending a suffix to that one pattern left the suite
# fully green, which is this row's own finding reappearing inside this row's
# own fix. The third mutant below now has to PRINT this string, so the
# negative is gated by a positive that uses the same name.
P_UNDERIVABLE='COULD NOT DERIVE'

# R-64 bound these three and gave each a POSITIVE. Until then each was
# NEGATIVE-ONLY: the suite required the tool never to print them and nothing
# anywhere required it ever to print them, so a typo in any one of the three
# made its assertion pass for good. `tests/negative_only.py` derives that
# property mechanically now, which is how these were found rather than by a
# reviewer happening to look.
P_Z_CLAUSE='-z "$OUT"'
P_NOISE_COMMENT='none of which are decision points'
P_SUITE_SENTINEL='R45_SUITE_SENTINEL'

# =============================================================================
# CASE 1 — a shell diff produces a list at all.
# =============================================================================
# The measured baseline: this exact invocation printed "no new falsifiable
# surface" for a commit that added several hundred lines of decision logic.
grep -q 'no new falsifiable surface' "$O04_OUT" \
  && check "O-04's shell diff no longer reports an empty surface" 1 \
  || check "O-04's shell diff no longer reports an empty surface" 0

grep -q 'scripts/approve.sh' "$O04_OUT" \
  && check "and the list names the script the commit added" 0 \
  || check "and the list names the script the commit added" 1

grep -qE '^new_surface: [0-9]+ item\(s\) added' "$O04_OUT" \
  && check "and it is a counted list in the tool's existing format" 0 \
  || check "and it is a counted list in the tool's existing format" 1

# =============================================================================
# CASE 2 — the two decision points the hand-enumeration missed are BOTH on it.
# =============================================================================
# These are not illustrative: they are the two the O-04 reviewer found by its
# own sweep after this tool reported nothing, and they are why R-45 exists.
grep -qF "$P_SHOW_RC" "$O04_OUT" \
  && check "the SHOW_RC guard reaches the list" 0 \
  || check "the SHOW_RC guard reaches the list" 1

# The OTHER half of that same `if`. One item for the whole condition would
# satisfy the assertion above while leaving this clause exactly as invisible as
# it was — which is the shape of the original miss.
grep -q 'SHOW_JSON' "$O04_OUT" \
  && check "and so does the other clause of that same condition" 0 \
  || check "and so does the other clause of that same condition" 1

# The create-before-destroy branch lives inside the embedded jq program, not in
# shell. A scanner that reads only shell `if` sees none of it.
grep -q "$P_JQ_BRANCH" "$O04_OUT" \
  && check "the create-before-destroy branch inside the embedded jq reaches it" 0 \
  || check "the create-before-destroy branch inside the embedded jq reaches it" 1

# =============================================================================
# CASE 3 — a compound condition is split into independently mutable clauses.
# =============================================================================
# In shell: `[ "$OUT_RC" -ne 0 ] || [ -z "$OUT" ]` is TWO guards.
_rc_items=$(grep -c "$P_RC_CLAUSE" "$SAMPLE_OUT")
_z_items=$(grep -c -- "$P_Z_CLAUSE" "$SAMPLE_OUT")
[ "$_rc_items" -ge 1 ] && [ "$_z_items" -ge 1 ] \
  && check "a shell || condition yields one item per clause" 0 \
  || { echo "   rc-clause items=$_rc_items  -z-clause items=$_z_items"
       check "a shell || condition yields one item per clause" 1; }

# Neither clause may arrive carrying the other, which is the single-item shape.
grep -E "$P_RC_CLAUSE" "$SAMPLE_OUT" | grep -- "$P_Z_CLAUSE" >/dev/null \
  && { echo "   a clause was emitted with its sibling attached:"
       grep -E "$P_RC_CLAUSE" "$SAMPLE_OUT" | sed 's/^/     /'
       check "and neither clause is emitted with its sibling attached" 1; } \
  || check "and neither clause is emitted with its sibling attached" 0

# In jq: `(.a? != null) and (.b? != null)` is likewise two.
_a_items=$(grep -c '\.a?' "$SAMPLE_OUT")
_b_items=$(grep -c '\.b?' "$SAMPLE_OUT")
[ "$_a_items" -ge 1 ] && [ "$_b_items" -ge 1 ] \
  && check "and a jq 'and' condition yields one item per clause" 0 \
  || { echo "   jq clause items: .a=$_a_items .b=$_b_items"
       check "and a jq 'and' condition yields one item per clause" 1; }

# A `case` arm is a decision point of its own.
grep -q 'fancy' "$SAMPLE_OUT" \
  && check "and each case arm is its own item" 0 \
  || check "and each case arm is its own item" 1

# A non-zero exit is a decision point: R-35 measured this whole class, and an
# exit status nothing asserts is a fail-open by default.
grep -qE 'exit 3' "$SAMPLE_OUT" \
  && check "and a non-zero exit is an item" 0 \
  || check "and a non-zero exit is an item" 1

# The permissive-default class: O-04 round 4 shipped `${ROW_COUNT:-0}`, which
# defaulted an unreadable count to the APPROVING value.
grep -q 'MODE:-plain' "$SAMPLE_OUT" \
  && check "and a \${VAR:-default} fallback is an item" 0 \
  || check "and a \${VAR:-default} fallback is an item" 1

# =============================================================================
# CASE 4 — all of the above is FALSIFIABLE: neutering the scanner goes RED.
# =============================================================================
# TWO mutants, because each proves one direction and neither proves both.
#
#   NEUTERED — `_shell_items` returns nothing, so the three decision points
#   CASES 1-3 name by hand must DISAPPEAR. This case emptied `SHELL_SURFACE`
#   instead until R-59: that table feeds only `_SHELL_HOW`, the advice lookup,
#   so emptying it raised `KeyError: 'branch clause'` and the three assertions
#   were satisfied by a TRACEBACK — which contains none of the strings they
#   grep for, and so passes against a correct scanner and a broken one alike.
#   The mutant now returns an empty list and its output is required to carry no
#   traceback. R-57 found and fixed the identical shape in its own CASE 4.
#
#   EVERYTHING — `_shell_items` emits one item per added line. The same three
#   assertions must go RED against it, which is what stops them being satisfied
#   by any output that merely fails to contain three strings.
MUTANT="$WORK/mutant.py"
CONTROL="$WORK/control.py"
UNDERIVABLE="$WORK/underivable.py"
python3 - "$NS" "$MUTANT" "$CONTROL" "$UNDERIVABLE" <<'MUT_EOF'
import sys
src = open(sys.argv[1]).read()
# The scanner's first statement, inside `_shell_items` and nowhere else.
anchor = "    stripped = text.strip()\n"
if src.count(anchor) != 1:
    sys.stderr.write("MUTANT: cannot locate the shell scanner's entry point\n")
    sys.exit(3)
neutered = src.replace(anchor, "    return []\n" + anchor)
everything = src.replace(
    anchor, anchor + '    return [("branch clause", stripped)] if stripped else []\n'
)
# The THIRD mutant leaves the scanner alone and blinds the file-header reader,
# so every `+++ b/<path>` line is unparseable: the run derives nothing, rather
# than finding nothing. It is the probe that exposed the hole the negative
# assertion closes, kept here as a permanent control instead of a one-off.
header = 'r"^\\+\\+\\+ b/(.+)$"'
if src.count(header) != 1:
    sys.stderr.write("MUTANT: cannot locate the file-header pattern\n")
    sys.exit(3)
underivable = src.replace(header, 'r"^ZZZZ b/(.+)$"')
if neutered == src or everything == src or underivable == src:
    sys.stderr.write("MUTANT: mutating the scanner changed nothing\n")
    sys.exit(3)
open(sys.argv[2], "w").write(neutered)
open(sys.argv[3], "w").write(everything)
open(sys.argv[4], "w").write(underivable)
MUT_EOF
_mutant_built=$?
[ "$_mutant_built" -eq 0 ] \
  && check "the shell scanner can be neutered in a copy" 0 \
  || check "the shell scanner can be neutered in a copy" 1

if [ "$_mutant_built" -eq 0 ]; then
  MUT_O04="$WORK/mutant_o04.out"
  MUT_SAMPLE="$WORK/mutant_sample.out"
  ns_run "$MUTANT" "$SELF_DIR" "$O04~1" "$O04" > "$MUT_O04"
  ns_run "$MUTANT" "$SANDBOX" "HEAD~1" "HEAD" > "$MUT_SAMPLE"

  # Each subject with its OWN run, both directions, named once. See the
  # helper's header: writing the output files per side is what review
  # measured as still repointable after R-63 bound the patterns.
  falsifiable "$P_SHOW_RC"   "the SHOW_RC guard"           "$SELF_DIR" "$O04~1" "$O04"
  falsifiable "$P_JQ_BRANCH" "the embedded-jq branch"      "$SELF_DIR" "$O04~1" "$O04"
  falsifiable "$P_RC_CLAUSE" "the synthetic script's clause" "$SANDBOX" "HEAD~1" "HEAD"

  # The mutation must produce an EMPTY LIST, not a crash. A traceback contains
  # none of the strings the three assertions above look for, so it would
  # satisfy all of them while proving nothing about the scanner. This is the
  # R-59 defect, gated here rather than described above.
  grep -q 'Traceback' "$MUT_O04" "$MUT_SAMPLE" \
    && { echo "   the mutant crashed instead of emitting nothing:"
         grep -m1 -A2 'Traceback' "$MUT_O04" "$MUT_SAMPLE" | sed 's/^/     /'
         check "and it does so by emitting NOTHING, not by crashing" 1; } \
    || check "and it does so by emitting NOTHING, not by crashing" 0

  # Absence of a traceback is not completion: a bare `sys.exit("msg")`, the
  # builder's own refusal, or an empty file would clear the check above while
  # leaving the three greps satisfied by nothing -- the R-59 vacuity one step
  # sideways. So require the marker a COMPLETED run prints, in both outputs.
  grep -q 'no new falsifiable surface' "$MUT_O04" \
    && check "and the neutered run RAN TO COMPLETION on O-04's diff" 0 \
    || check "and the neutered run RAN TO COMPLETION on O-04's diff" 1

  grep -q 'no new falsifiable surface' "$MUT_SAMPLE" \
    && check "and on the synthetic one" 0 \
    || check "and on the synthetic one" 1

  # A COMPLETED run is still not a DERIVED one. The tool fails closed on a file
  # it cannot read, and that run goes on to print the very marker required
  # above, with an empty list -- so a mutant that leaves the scanner INTACT and
  # blinds the `+++ b/<path>` header reader satisfies every check above it.
  # Measured against this suite before this assertion existed, and again after:
  # /home/ubuntu/.claude-bg/r63_probe_both.log. R-60 closed the same shape in
  # the python copy by blinding `_new_source`; that route reaches PYTHON files
  # only, so it is not the one that reaches these two diffs -- the header reader
  # is, and R-63's row has been corrected to say so.
  grep -q "$P_UNDERIVABLE" "$MUT_O04" "$MUT_SAMPLE" \
    && { echo "   the neutered run derived no surface at all:"
         grep -m1 -A2 "$P_UNDERIVABLE" "$MUT_O04" "$MUT_SAMPLE" | sed 's/^/     /'
         check "and the shell surface was DERIVED and empty, not underivable" 1; } \
    || check "and the shell surface was DERIVED and empty, not underivable" 0

  # ...and that negative is gated by this positive, or it is one more string
  # tied to nothing: the mutant that derives nothing must SAY so, in the words
  # the check above greps for, and must fail closed while doing it. Without
  # this, a suffix typed into the pattern above goes unnoticed -- which review
  # measured, inside this row's own fix, as the finding this row exists to
  # close. It also puts the vacuity on the record in BOTH directions: the same
  # run prints the completion marker two checks above, which is exactly why
  # that marker cannot stand alone.
  UND_O04="$WORK/underivable_o04.out"
  ns_run "$UNDERIVABLE" "$SELF_DIR" "$O04~1" "$O04" > "$UND_O04"
  _und_rc=$?

  grep -q "$P_UNDERIVABLE" "$UND_O04" \
    && check "a run that derives nothing SAYS so, in the words that check greps for" 0 \
    || check "a run that derives nothing SAYS so, in the words that check greps for" 1

  [ "$_und_rc" -ne 0 ] \
    && check "and it fails closed rather than exiting 0" 0 \
    || check "and it fails closed rather than exiting 0" 1

  grep -q 'no new falsifiable surface' "$UND_O04" \
    && check "and it ALSO prints the completion marker, which is why that marker cannot stand alone" 0 \
    || check "and it ALSO prints the completion marker, which is why that marker cannot stand alone" 1

  # The other direction. Each string below is the subject of one disappearance
  # assertion above; finding it in the EVERYTHING mutant's output is that
  # assertion measured RED, which is the only thing that distinguishes "the
  # scanner stopped working" from "this output happens to lack three strings".
  CTL_O04="$WORK/control_o04.out"
  CTL_SAMPLE="$WORK/control_sample.out"
  ns_run "$CONTROL" "$SELF_DIR" "$O04~1" "$O04" > "$CTL_O04"
  ns_run "$CONTROL" "$SANDBOX" "HEAD~1" "HEAD" > "$CTL_SAMPLE"

  grep -q 'Traceback' "$CTL_O04" "$CTL_SAMPLE" \
    && { echo "   the control crashed, so its output proves nothing either:"
         grep -m1 -A2 'Traceback' "$CTL_O04" "$CTL_SAMPLE" | sed 's/^/     /'
         check "and the control emits that surface rather than crashing" 1; } \
    || check "and the control emits that surface rather than crashing" 0
else
  for _l in "the SHOW_RC guard" "the embedded-jq branch" "the synthetic script's clause"; do
    check "$_l: the real run EMITS it" 1
    check "$_l: and with the scanner neutered it DISAPPEARS" 1
    check "$_l: and a scanner emitting everything brings it back, so that absence is measured" 1
  done
  check "and it does so by emitting NOTHING, not by crashing" 1
  check "and the neutered run RAN TO COMPLETION on O-04's diff" 1
  check "and on the synthetic one" 1
  check "and the shell surface was DERIVED and empty, not underivable" 1
  check "a run that derives nothing SAYS so, in the words that check greps for" 1
  check "and it fails closed rather than exiting 0" 1
  check "and it ALSO prints the completion marker, which is why that marker cannot stand alone" 1
  check "and the control emits that surface rather than crashing" 1
fi

# =============================================================================
# CASE 5 — noise discipline: what is deliberately NOT a decision point.
# =============================================================================
# A list nobody can work through is a list nobody works through. The sample
# file's comment carries a close paren, a ${VAR:-default} and the word elif.

# tests/*.sh is out of scope BY DECISION, and the sentinel proves it rather
# than assuming it: the suite file committed above contains an `if` that would
# be unmistakable in the output.

# -----------------------------------------------------------------------------
# ...AND BOTH OF THOSE ABSENCES ARE MEASUREMENTS, NOT WISHES.
# Each assertion above passes against any output lacking its string, so each
# needs something that requires the string to be PRESENT somewhere, or a typo
# in it is undetectable and the case silently stops testing. R-64 measured that
# both of them had no such requirement anywhere in this repo.
#   * the comment line: CASE 4's control emits one item per added line, so a
#     scanner with no noise discipline at all WOULD list it.
#   * the suite sentinel: nothing emits it while the exclusion holds, so the
#     only honest control is a copy with the exclusion REMOVED.
# -----------------------------------------------------------------------------
if [ "$_mutant_built" -eq 0 ]; then
  suppressed "$P_NOISE_COMMENT" "a comment line" "$SANDBOX" "HEAD~1" "HEAD" "$CONTROL"
else
  check "a comment line: the real run does NOT emit it" 1
  check "a comment line: and the copy that should emit it DOES, so that absence is measured" 1
fi

EXCLUDED="$WORK/excluded.py"
python3 - "$NS" "$EXCLUDED" <<'EXC_EOF'
import sys
src = open(sys.argv[1]).read()
# `_is_shell`'s whole body: the exclusion this case exists to prove.
anchor = 'return path.endswith(".sh") and "tests/" not in path'
if src.count(anchor) != 1:
    sys.stderr.write("MUTANT: cannot locate the tests/ exclusion\n")
    sys.exit(3)
open(sys.argv[2], "w").write(src.replace(anchor, 'return path.endswith(".sh")'))
EXC_EOF
_exc_built=$?
[ "$_exc_built" -eq 0 ] \
  && check "the tests/ exclusion can be dropped in a copy" 0 \
  || check "the tests/ exclusion can be dropped in a copy" 1

if [ "$_exc_built" -eq 0 ]; then
  suppressed "$P_SUITE_SENTINEL" "a tests/*.sh condition" "$SANDBOX" "HEAD~1" "HEAD" "$EXCLUDED"
else
  check "a tests/*.sh condition: the real run does NOT emit it" 1
  check "a tests/*.sh condition: and the copy that should emit it DOES, so that absence is measured" 1
fi

# A `)` that closes something is not a case arm. MEASURED: over O-04's diff
# an ungated arm pattern claimed four, of which `end)` -- closing an embedded
# jq program -- was one, and half the category was junk.
python3 - "$SAMPLE_OUT" <<'ARM_EOF'
import re, sys
out = open(sys.argv[1]).read()
arms = re.findall(r"\[case arm\s*\][^\n]*\n\s*(.+)", out)
junk = [a.strip() for a in arms if a.strip() in ("end", "helper", "'")]
if junk:
    print("   emitted as case arms: " + ", ".join(repr(j) for j in junk))
    sys.exit(1)
if not arms:
    print("   no case arms at all -- the assertion would be vacuous")
    sys.exit(1)
sys.exit(0)
ARM_EOF
check "a jq 'end)' and a function definition are not case arms" $?

# And the decision is RECORDED where the exclusion lives, not only here: an
# undocumented exclusion reads as an oversight the next time someone widens it,
# and an assertion that merely greps for the word `tests/` would pass against
# the file as it stood BEFORE this item -- which is a vacuous assertion.
grep -q 'EXCLUDED BY DECISION' "$NS" \
  && check "and the exclusion is explained where it lives, not only here" 0 \
  || check "and the exclusion is explained where it lives, not only here" 1

# =============================================================================
# CASE 6 — every shell item carries a locator that resolves.
# =============================================================================
# Ten identical `exit 1` rows with no line number are not a checklist. The
# locator must also be TRUE: a wrong line number sends the reader to the wrong
# guard, which is worse than none.
python3 - "$SAMPLE_OUT" "$SANDBOX" <<'LOC_EOF'
import re, sys
out = open(sys.argv[1]).read()
root = sys.argv[2]
locs = re.findall(r"(scripts/[A-Za-z0-9_./-]+\.sh):(\d+)", out)
if not locs:
    print("   no path:line locator found in the shell items")
    sys.exit(1)
bad = []
for path, line in locs:
    try:
        src = open(f"{root}/{path}").read().split("\n")
    except OSError as exc:
        bad.append(f"{path}:{line} unreadable ({exc})")
        continue
    n = int(line)
    if not (1 <= n <= len(src)):
        bad.append(f"{path}:{line} is out of range (file has {len(src)} lines)")
if bad:
    print("   " + "\n   ".join(bad))
    sys.exit(1)
sys.exit(0)
LOC_EOF
check "every shell item carries a path:line locator that resolves" $?

# The locator must point at the line the item was READ FROM. Checked on one
# item whose text is unique in the sample, so the assertion cannot pass by
# landing on a coincidentally similar line.
python3 - "$SAMPLE_OUT" "$SANDBOX" "$P_RC_CLAUSE" <<'EXACT_EOF'
import re, sys
out = open(sys.argv[1]).read()
root = sys.argv[2]
subject = sys.argv[3]          # the same binding CASES 3 and 4 grep for
m = re.search(r"(scripts/sample\.sh):(\d+)\n\s*(.*" + re.escape(subject) + r".*)", out)
if not m:
    print(f"   the {subject} item has no locator to check")
    sys.exit(1)
path, line, name = m.group(1), int(m.group(2)), m.group(3).strip()
src = open(f"{root}/{path}").read().split("\n")
target = src[line - 1]
if subject not in target:
    print(f"   {path}:{line} is {target!r}, which does not carry the item {name!r}")
    sys.exit(1)
sys.exit(0)
EXACT_EOF
check "and it points at the line the item was read from" $?

# =============================================================================
# CASE 7 — the R-30 contract the tool already had is not broken by any of this.
# =============================================================================
# It reports, it does not judge; it exits 0 unless the diff is unreadable; and
# it prints the three-causes reminder, which is the one piece of its output
# that stops a surviving mutation being recorded as a verdict.
ns_run "$NS" "$SANDBOX" "HEAD~1" "HEAD" >/dev/null 2>&1
check "the tool still exits 0 on a diff it can read" $?

# `SHELL_SURFACE` is a pair: a LABEL and the advice printed beside every item
# carrying it. CASE 4 used to mutate that table, so the advice was covered by
# accident; R-59 moved the mutation onto the scanner, which is correct and left
# the advice uncovered -- measured by the reviewer, who replaced the `branch
# clause` advice with a sentinel and saw the suite stay green. An item whose
# advice is empty tells the reader to mutate nothing in particular.
grep -q 'neuter this CLAUSE alone' "$O04_OUT" \
  && check "and each item still carries the advice its table pairs with the label" 0 \
  || check "and each item still carries the advice its table pairs with the label" 1

grep -q 'THREE possible causes' "$SAMPLE_OUT" \
  && check "and still prints the three-causes reminder" 0 \
  || check "and still prints the three-causes reminder" 1

# A MODIFIED script, not only an added one — the common case by far, and the
# one a tool keyed on new files would silently skip.
python3 - "$SANDBOX/scripts/sample.sh" <<'EDIT_EOF'
import sys
p = sys.argv[1]
src = open(p).read()
frm = "exit 0\n"
assert src.count(frm) == 1, src.count(frm)
open(p, "w").write(src.replace(frm, 'if [ -n "${R45_LATE_GUARD:-}" ]; then exit 7; fi\nexit 0\n'))
EDIT_EOF
git -C "$SANDBOX" add -A
git -C "$SANDBOX" -c commit.gpgsign=false commit -qm "modify sample"
MOD_OUT="$WORK/modified.out"
ns_run "$NS" "$SANDBOX" "HEAD~1" "HEAD" > "$MOD_OUT"
grep -q 'R45_LATE_GUARD' "$MOD_OUT" \
  && check "and a MODIFIED script's new guard reaches the list" 0 \
  || check "and a MODIFIED script's new guard reaches the list" 1

# The .tf surface still works — this item must not have traded one language for
# the other. R-39's commit is a `.tf` change with known surface.
TF_OUT="$WORK/tf.out"
ns_run "$NS" "$SELF_DIR" "HEAD~1" "HEAD" > "$TF_OUT" 2>&1
grep -qE '^new_surface: ([0-9]+ item\(s\)|no new falsifiable surface)' "$TF_OUT" \
  && check "and the .tf path still answers in its own format" 0 \
  || check "and the .tf path still answers in its own format" 1

echo
echo "test_r45_shell_surface: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
