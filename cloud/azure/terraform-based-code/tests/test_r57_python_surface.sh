#!/usr/bin/env bash
# =============================================================================
# tests/test_r57_python_surface.sh — `new_surface.py` must derive an R-30
# mutation list for a PYTHON item, not only for a `.tf` or `scripts/*.sh` one
# (R-57).
#
# THE DEFECT, MEASURED RATHER THAN SUPPOSED. R-45 taught this tool to read
# shell, and the commit that did so was itself ~180 added lines of branch logic
# in `tests/new_surface.py`. Run on its own diff the tool printed "no new
# falsifiable surface" — so the item that exists to stop a mutation list being
# assembled from memory had its OWN list assembled from memory. The Python
# under `tests/` is not scaffolding: `check_refs.py` gates every commit,
# `new_surface.py` produces the R-30 list itself, and `mutation_sweep.py`,
# `msg_sweep.py` and `enumerate_egress_spellings.py` each decide what counts as
# covered. A blind spot there is a blind spot in every item's evidence.
#
# WHAT THIS PINS, and the second is the one that matters:
#
#   1. a `tests/*.py` diff produces a list at all — checked on the commit the
#      row's Acceptance names, not on a synthetic stand-in;
#   2. that list SPLITS A COMPOUND CONDITION INTO ITS CLAUSES, so `a or b` is
#      two independently mutable items, and it carries the other two shapes
#      the Acceptance names: a non-zero `return`/`sys.exit`, and an `except`
#      handler — a handler nothing reaches is a fail-open with a comment on it;
#   3. the list stays SMALL enough to work through. Python's noise is not
#      shell's: a DOCSTRING is executable-looking prose, and this repo's
#      docstrings discuss the very guards below. The scan is therefore an AST
#      walk rather than a regex sweep, which makes a string constant incapable
#      of being a decision point by construction rather than by exclusion.
#
# WHY CASE 4 EXISTS. It mutates the WALK in a copy, in BOTH directions, and
# requires the earlier cases' subjects to react: they must vanish when the walk
# emits nothing, and reappear when it emits one item per added line. It first
# emptied `PYTHON_SURFACE` instead, which review showed earns nothing: that
# table feeds only the advice dictionary, so emptying it raises `KeyError` and
# the three assertions were then satisfied by a TRACEBACK rather than by an
# empty list -- a mutation that cannot tell a correct walk from a broken one.
# The banner also claimed every assertion here would pass against a tool that
# emits one item per line; review built that strawman, ran the suite against it,
# and the claim was FALSE. That sentence then carried a COUNT of the failures it
# measured, which no check asserted; R-60 deletes the figure rather than retype
# it, per the STOPPING RULE's "gated or gone". Both sentences were wrong in the
# same direction, which is the direction prose always goes. The neutered mutant
# now returns no items and its output is required to carry no traceback, and the
# second mutant below is the control that makes the three disappearance
# assertions measurable at all.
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

# R-45's own commit — the measured instance named in R-57's Acceptance, which
# requires that running the tool on it lists that table's branch logic. It is
# committed history, so a missing object is a broken checkout, not a reason to
# skip: a suite that quietly passes when its subject is absent is the fail-open
# this repo keeps closing.
R45="cfceabd"
git -C "$SELF_DIR" cat-file -e "$R45^{commit}" 2>/dev/null \
  || die "commit $R45 (R-45, which added SHELL_SURFACE) is not in this checkout"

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

R45_OUT="$WORK/r45.out"
ns_run "$NS" "$SELF_DIR" "$R45~1" "$R45" > "$R45_OUT"

# -----------------------------------------------------------------------------
# A sandbox repo, so the synthetic cases exercise the real `git diff` path the
# tool uses rather than a hand-fed string. Identity is set per-invocation and
# locally: this must never adopt the operator's git identity.
# -----------------------------------------------------------------------------
SANDBOX="$WORK/sandbox"
mkdir -p "$SANDBOX/tests"
git -C "$SANDBOX" init -q
git -C "$SANDBOX" config user.email "r57@test.invalid"
git -C "$SANDBOX" config user.name  "r57 suite"
echo "base" > "$SANDBOX/README.md"
git -C "$SANDBOX" add -A
git -C "$SANDBOX" -c commit.gpgsign=false commit -qm base

# One synthetic module carrying one instance of every shape this suite claims
# the tool reads, and several it claims the tool IGNORES.
cat > "$SANDBOX/tests/sample.py" <<'SAMPLE_EOF'
#!/usr/bin/env python3
"""A module docstring that discusses `if value is None or mode == "docstring"`,
an `except RuntimeError:` handler and a `return 97`, none of which are decision
points: they are prose, and this repo's docstrings routinely describe the very
guards the tool is listing."""

import sys

# A comment carrying if R57_COMMENT_SENTINEL and sys.exit(96) and except KeyError
R57_ASSIGNMENT_SENTINEL = "not a decision point"


def classify(value, mode):
    if value is None or mode == "strict":
        return 3
    if value > 0 and mode != "loose":
        return 0
    try:
        parsed = int(value)
    except ValueError:
        return 4
    except (TypeError, OverflowError):
        parsed = 0
    if parsed:
        sys.exit(5)
    if mode == "bare":
        exit(6)
    if mode == "silent":
        # Spelled with NO status: it states nothing, so it is not an item.
        sys.exit()
    if mode == "indirect":
        # A call whose func is neither a Name nor an Attribute.
        (lambda status: status)(12)
    if mode == "raised":
        raise SystemExit(7)
    # An ordinary call with a literal argument. If the name filter ever stops
    # filtering, this becomes an "exit" and the category means nothing.
    noise = round(7)
    return noise * 0


def helper(one, two):
    return one + two


def flag():
    # `True` is an int to Python and a status to nobody. If the bool guard in
    # `_py_nonzero` is ever dropped this becomes a "non-zero exit".
    return True


def spans(alpha, beta, gamma):
    if (alpha > 1
            and helper(beta,
                       gamma) > 2):
        return 13
    return 0


def main():
    return 0


if __name__ == "__main__":
    sys.exit(main())
SAMPLE_EOF
# HCL, which is NOT valid python. If the python walk ever claims a file the
# other tables own, this file stops parsing and gets named as underivable --
# so one `.tf` pins the routing that no assertion about python output can.
# Fixture python, which is harness scaffolding in the way the suites are. The
# scan excludes it BY DECISION and this file is what makes that decision
# visible: review measured that narrowing the scope left the suite green.
mkdir -p "$SANDBOX/tests/data"
cat > "$SANDBOX/tests/data/driver_fixture.py" <<'DATA_EOF'
import sys
if R57_FIXTURE_SENTINEL:
    sys.exit(21)
DATA_EOF
cat > "$SANDBOX/infra.tf" <<'TF_EOF'
resource "azurerm_resource_group" "x" {
  name = "y"
}
TF_EOF
git -C "$SANDBOX" add -A
git -C "$SANDBOX" -c commit.gpgsign=false commit -qm "add sample"

SAMPLE_OUT="$WORK/sample.out"
ns_run "$NS" "$SANDBOX" "HEAD~1" "HEAD" > "$SAMPLE_OUT"

# -----------------------------------------------------------------------------
# THE THREE SUBJECTS, NAMED ONCE FOR THE WHOLE FILE.
#
# Each is used by a POSITIVE assertion below (the real tool emits it), by its
# CASE 4 disappearance assertion (the neutered walk does not) and by that
# assertion's CASE 4 control (a walk emitting everything does). Binding them
# once is not tidiness. Written out at each site they drift, and then the
# control gates a string the assertion does not use -- the vacuity CASE 4
# exists to close, one step sideways.
#
# R-60 round 1 measured the half-closed version: bound inside CASE 4 only,
# these were tied to nothing the tool emits, and setting the clause subject to
# `none of which are decision` -- a string from the sample's DOCSTRING, which
# CASE 5 asserts is never surface -- left the whole suite green. Tied to the
# positive assertions as well, that substitution reddens CASE 2, because the
# real tool must emit the subject before CASE 4 may reason about its absence.
# -----------------------------------------------------------------------------
P_BRANCH='in_case'
P_CLAUSE='value is None'
P_HANDLER='except ValueError'

# -----------------------------------------------------------------------------
# AND THE SUBJECTS THIS SUITE REQUIRES TO BE *ABSENT*, BOUND FOR THE SAME REASON.
# R-64 derived them with `tests/negative_only.py`: every one was NEGATIVE-ONLY --
# asserted never to appear, and required by nothing anywhere to ever appear. A
# typo in any of them made its assertion pass permanently, and no reviewer had
# looked for the shape because every earlier instance was found by looking at
# one item. Each now has a POSITIVE beside it, naming what WOULD emit it.
# -----------------------------------------------------------------------------
P_NOISE_DOC='none of which are decision'
P_COMMENT_SENTINEL='R57_COMMENT_SENTINEL'
P_ASSIGN_SENTINEL='R57_ASSIGNMENT_SENTINEL'
P_FIXTURE_SENTINEL='R57_FIXTURE_SENTINEL'
P_UNDERIVABLE='COULD NOT DERIVE'
# A LITERAL, not the anchored regex it was: the helpers below read every
# subject as a fixed string, because the other subjects carry parentheses
# that no single regex dialect reads the same way.
P_UNCHANGED_RETURN='return 3'
P_UNCHANGED_EXIT='sys.exit(5)'
P_UNCHANGED_CLAUSE='alpha > 1'
P_UNCHANGED_HANDLER='except (TypeError, OverflowError)'

# =============================================================================
# CASE 1 — a tests/*.py diff produces a list at all.
# =============================================================================
# The measured baseline: this exact invocation printed "no new falsifiable
# surface" for the commit that added ~180 lines of branch logic to this very
# tool. That is the Acceptance's own oracle.
grep -q 'no new falsifiable surface' "$R45_OUT" \
  && check "R-45's own python diff no longer reports an empty surface" 1 \
  || check "R-45's own python diff no longer reports an empty surface" 0

grep -q 'tests/new_surface.py' "$R45_OUT" \
  && check "and the list names the python file the commit changed" 0 \
  || check "and the list names the python file the commit changed" 1

grep -qE '^new_surface: [0-9]+ item\(s\) added' "$R45_OUT" \
  && check "and it is a counted list in the tool's existing format" 0 \
  || check "and it is a counted list in the tool's existing format" 1

# The Acceptance says "must list THAT TABLE'S BRANCH LOGIC", so name the
# conditions R-45 actually added rather than settling for a non-empty list.
grep -q "$P_BRANCH" "$R45_OUT" \
  && check "and the shell table's own case-state guard reaches the list" 0 \
  || check "and the shell table's own case-state guard reaches the list" 1

grep -q '_NOT_A_PATTERN' "$R45_OUT" \
  && check "and so does the arm filter's own membership clause" 0 \
  || check "and so does the arm filter's own membership clause" 1

# =============================================================================
# CASE 2 — the three shapes the Acceptance names are each on the list.
# =============================================================================
grep -qE "$P_CLAUSE" "$SAMPLE_OUT" \
  && check "an if condition is an item" 0 \
  || check "an if condition is an item" 1

grep -qE "$P_HANDLER" "$SAMPLE_OUT" \
  && check "and an except handler is an item" 0 \
  || check "and an except handler is an item" 1

grep -qE 'except \(TypeError, OverflowError\)' "$SAMPLE_OUT" \
  && check "and a multi-exception handler is one item naming both" 0 \
  || check "and a multi-exception handler is one item naming both" 1

grep -qE 'return 3' "$SAMPLE_OUT" \
  && check "and a non-zero return is an item" 0 \
  || check "and a non-zero return is an item" 1

grep -qE 'sys\.exit\(5\)' "$SAMPLE_OUT" \
  && check "and a non-zero sys.exit is an item" 0 \
  || check "and a non-zero sys.exit is an item" 1

# The same act, spelled three ways. A category that catches one spelling
# teaches the reader the others are covered, which is how a gap survives
# review: the comment in the tool claims all three, so all three are pinned.
grep -qE '(^|[^.])exit\(6\)' "$SAMPLE_OUT" \
  && check "and so is a bare exit(), not only sys.exit()" 0 \
  || check "and so is a bare exit(), not only sys.exit()" 1

grep -qE 'SystemExit\(7\)' "$SAMPLE_OUT" \
  && check "and so is a raised SystemExit" 0 \
  || check "and so is a raised SystemExit" 1

# =============================================================================
# CASE 3 — a compound condition is split into independently mutable clauses.
# =============================================================================
# `value is None or mode == "strict"` is TWO guards. One item for the whole
# condition is precisely the granularity at which R-45's SHOW_RC miss happened.
_none_items=$(grep -c 'value is None' "$SAMPLE_OUT")
_strict_items=$(grep -c "mode == 'strict'" "$SAMPLE_OUT")
[ "$_none_items" -ge 1 ] && [ "$_strict_items" -ge 1 ] \
  && check "a python 'or' condition yields one item per clause" 0 \
  || { echo "   none-clause items=$_none_items  strict-clause items=$_strict_items"
       check "a python 'or' condition yields one item per clause" 1; }

# Counted, not phrased as an absence. Written first as `grep A | grep B` with
# the PASS on the `||` branch, which passes whenever the left grep matches
# nothing -- so it would have gone green against a tool that emitted no
# clauses at all. Second instance of that shape in this suite; both are now
# assertions that state what must be TRUE.
python3 - "$SAMPLE_OUT" <<'SPLIT_EOF'
import re, sys
out = open(sys.argv[1]).read()
names = re.findall(r"\[branch clause\s*\][^\n]*\n\s*(.+)", out)
lone = [n.strip() for n in names if n.strip() == "value is None"]
joined = [n.strip() for n in names if "value is None" in n and "strict" in n]
if not lone:
    print("   the clause was never emitted on its own")
    sys.exit(1)
if joined:
    print("   emitted carrying its sibling: " + ", ".join(repr(j) for j in joined))
    sys.exit(1)
sys.exit(0)
SPLIT_EOF
check "and neither clause is emitted with its sibling attached" $?

# And the same for `and`.
_gt_items=$(grep -c 'value > 0' "$SAMPLE_OUT")
_loose_items=$(grep -c "mode != 'loose'" "$SAMPLE_OUT")
[ "$_gt_items" -ge 1 ] && [ "$_loose_items" -ge 1 ] \
  && check "and a python 'and' condition yields one item per clause" 0 \
  || { echo "   gt-clause items=$_gt_items  loose-clause items=$_loose_items"
       check "and a python 'and' condition yields one item per clause" 1; }

# =============================================================================
# CASE 4 — all of the above is FALSIFIABLE: mutating the python WALK goes RED.
# =============================================================================
# TWO mutants, because each proves one direction and neither proves both.
#
#   NEUTERED — `_python_items` returns nothing, so the three decision points
#   CASES 1-3 name by hand must DISAPPEAR. This case emptied `PYTHON_SURFACE`
#   instead until R-57: that table feeds only `_PY_HOW`, the advice lookup, so
#   emptying it raised `KeyError` and the three assertions were satisfied by a
#   TRACEBACK -- which contains none of the strings they grep for, and so passes
#   against a correct walk and a broken one alike. R-59 found the identical
#   shape in R-45's copy. THE BANNER HERE WENT ON DESCRIBING THE TABLE MUTANT
#   AFTER R-57 REPLACED IT, so this case was read by its description and its
#   description named code that no longer existed; that is R-60's (a), and the
#   text now names the mutation the lines below actually build.
#
#   EVERYTHING — `_python_items` emits one item per added line. The same three
#   assertions must go RED against it, which is the half R-59 added for shell
#   and R-60 adds here. Without it, a disappearance assertion is satisfied by a
#   grep PATTERN THAT MATCHES NOTHING exactly as well as by a walk that stopped
#   working: R-60 measured that directly, appending a nonsense suffix to all
#   three patterns in a copy of this file and watching the suite stay green.
MUTANT="$WORK/mutant.py"
CONTROL="$WORK/control.py"
# R-64's three: each one makes the tool EMIT a string this suite elsewhere
# requires to be absent, so that absence becomes a measurement.
UNDERIVABLE="$WORK/underivable.py"
UNEXCLUDED="$WORK/unexcluded.py"
UNTOUCHED="$WORK/untouched.py"

python3 - "$NS" "$MUTANT" "$CONTROL" "$UNDERIVABLE" "$UNEXCLUDED" "$UNTOUCHED" <<'MUT_EOF'
import sys
src = open(sys.argv[1]).read()
# The walk's entry point, inside `_python_items` and nowhere else. The insert
# goes AFTER the parse in both mutants, so a file that does not parse still
# raises SyntaxError and the caller still fails closed. That is GATED, not
# asserted here: see the two checks beside the unparseable fixture below, which
# run THIS mutant and go red if the insert is moved before the parse.
anchor = "    tree = ast.parse(src)\n"
if src.count(anchor) != 1:
    sys.stderr.write("MUTANT: cannot locate the python walk's entry point\n")
    sys.exit(3)
neutered = src.replace(anchor, anchor + "    return []\n")
everything = src.replace(
    anchor,
    anchor
    + "    _lines = src.splitlines()\n"
    + '    return [("branch clause", _n, _lines[_n - 1].strip())\n'
    + "            for _n in sorted(added)\n"
    + "            if _n <= len(_lines) and _lines[_n - 1].strip()]\n",
)
# R-64's three, each the only honest control for an absence this suite asserts.
# A file the tool cannot READ: it fails closed and names it, which is the one
# route that makes `COULD NOT DERIVE` appear.
und_anchor = "def _new_source(path, revs):\n"
# The tests/data exclusion, whose whole proof is a sentinel that must stay unseen.
exc_anchor = 'return path.endswith(".py") and "tests/data/" not in path'
# The added-lines filter, which has TWO spellings: the `_py_touches` helper
# that clauses, returns and calls go through, and an inline `node.lineno in
# added` that the except-handler branch uses instead, because a handler is
# pinned to its HEADER line. Neutering only the helper left the handler subject
# with no control at all -- measured, after the first version of this mutant
# did exactly that and the handler positive stayed red.
touch_anchor = ('    end = getattr(node, "end_lineno", None) or node.lineno\n'
                "    return any(n in added for n in range(node.lineno, end + 1))\n")
handler_anchor = "            if node.lineno in added:\n"
for name, a in (("_new_source", und_anchor), ("the tests/data exclusion", exc_anchor),
                ("the added-lines filter", touch_anchor),
                ("the handler's own added-lines test", handler_anchor)):
    if src.count(a) != 1:
        sys.stderr.write(f"MUTANT: cannot locate {name}\n")
        sys.exit(3)
underivable = src.replace(und_anchor, und_anchor + "    return None\n")
unexcluded = src.replace(exc_anchor, 'return path.endswith(".py")')
untouched = src.replace(touch_anchor, "    return True\n").replace(
    handler_anchor, "            if True:\n")
if (neutered == src or everything == src or underivable == src
        or unexcluded == src or untouched == src):
    sys.stderr.write("MUTANT: mutating the walk changed nothing\n")
    sys.exit(3)
open(sys.argv[2], "w").write(neutered)
open(sys.argv[3], "w").write(everything)
open(sys.argv[4], "w").write(underivable)
open(sys.argv[5], "w").write(unexcluded)
open(sys.argv[6], "w").write(untouched)
MUT_EOF
_mutant_built=$?
[ "$_mutant_built" -eq 0 ] \
  && check "the python walk can be mutated in a copy, both directions" 0 \
  || check "the python walk can be mutated in a copy, both directions" 1

if [ "$_mutant_built" -eq 0 ]; then
  MUT_R45="$WORK/mutant_r45.out"
  MUT_SAMPLE="$WORK/mutant_sample.out"
  ns_run "$MUTANT" "$SELF_DIR" "$R45~1" "$R45" > "$MUT_R45"
  ns_run "$MUTANT" "$SANDBOX" "HEAD~1" "HEAD" > "$MUT_SAMPLE"

  # Each subject with its OWN run, both directions, named once -- R-64's
  # clause (a). See the helper's header: naming the output files per side left
  # every one of these repointable at another run's output.
  falsifiable "$P_BRANCH"  "R-45's own branch logic"      "$SELF_DIR" "$R45~1" "$R45"
  falsifiable "$P_CLAUSE"  "the synthetic module's clause" "$SANDBOX" "HEAD~1" "HEAD"
  falsifiable "$P_HANDLER" "its except handler"            "$SANDBOX" "HEAD~1" "HEAD"

  # The mutation must produce an EMPTY LIST, not a crash. A traceback contains
  # none of the strings the three assertions look for, so it would satisfy all
  # of them while proving nothing about the walk.
  grep -q 'Traceback' "$MUT_R45" "$MUT_SAMPLE" \
    && { echo "   the mutant crashed instead of emitting nothing:"
         grep -m1 -A2 'Traceback' "$MUT_SAMPLE" | sed 's/^/     /'
         check "and it does so by emitting NOTHING, not by crashing" 1; } \
    || check "and it does so by emitting NOTHING, not by crashing" 0


  # Absence of a traceback is not completion: a bare `sys.exit("msg")` or an
  # empty file would clear the check above while leaving the three greps
  # satisfied by nothing -- the R-59 vacuity one step sideways. So require, on
  # each output, the marker only a COMPLETED run prints. The two markers DIFFER
  # and are quoted from what each run was measured to print: R-45's diff goes
  # fully quiet, while the sandbox still carries its `.tf` item, which is the
  # same assertion doing double duty -- it proves the neutering was confined to
  # the PYTHON walk and did not take the other tables down with it.
  grep -q 'no new falsifiable surface' "$MUT_R45" \
    && check "and the neutered run RAN TO COMPLETION on R-45's diff" 0 \
    || check "and the neutered run RAN TO COMPLETION on R-45's diff" 1

  grep -q 'item(s) added vs' "$MUT_SAMPLE" \
    && check "and on the synthetic one" 0 \
    || check "and on the synthetic one" 1

  grep -q 'infra\.tf:' "$MUT_SAMPLE" \
    && check "and only the PYTHON walk went quiet: the .tf item survives it" 0 \
    || check "and only the PYTHON walk went quiet: the .tf item survives it" 1

  # AND THE SURFACE WAS DERIVED, NOT MERELY ABSENT. The tool fails closed on a
  # python file it cannot read, printing COULD NOT DERIVE and then, separately,
  # the same "no new falsifiable surface" line the markers above accept. So a
  # mutant that leaves the walk INTACT and blinds `_new_source` satisfies every
  # assertion above: R-60 round 1 built exactly that and measured the suite
  # green. That is the R-59 "absence is not completion" class one step further,
  # and it is why this assertion is NEGATIVE while the two above are positive.
  grep -q "$P_UNDERIVABLE" "$MUT_R45" "$MUT_SAMPLE" \
    && { echo "   the mutant could not READ the python it was meant to walk:"
         grep -m1 -A2 "$P_UNDERIVABLE" "$MUT_R45" "$MUT_SAMPLE" | sed 's/^/     /'
         check "and the python surface was DERIVED and empty, not underivable" 1; } \
    || check "and the python surface was DERIVED and empty, not underivable" 0

  # The other direction. Each string below is the subject of one disappearance
  # assertion above; finding it in the EVERYTHING mutant's output is that
  # assertion measured RED, which is the only thing that distinguishes "the
  # walk stopped working" from "this grep pattern matches nothing anywhere".
  CTL_R45="$WORK/control_r45.out"
  CTL_SAMPLE="$WORK/control_sample.out"
  ns_run "$CONTROL" "$SELF_DIR" "$R45~1" "$R45" > "$CTL_R45"
  ns_run "$CONTROL" "$SANDBOX" "HEAD~1" "HEAD" > "$CTL_SAMPLE"

  grep -q 'Traceback' "$CTL_R45" "$CTL_SAMPLE" \
    && { echo "   the control crashed, so its output proves nothing either:"
         grep -m1 -A2 'Traceback' "$CTL_R45" "$CTL_SAMPLE" | sed 's/^/     /'
         check "and the control emits that surface rather than crashing" 1; } \
    || check "and the control emits that surface rather than crashing" 0
else
  for _l in "R-45's own branch logic" "the synthetic module's clause" "its except handler"; do
    check "$_l: the real run EMITS it" 1
    check "$_l: and with the scanner neutered it DISAPPEARS" 1
    check "$_l: and a scanner emitting everything brings it back, so that absence is measured" 1
  done
  check "and it does so by emitting NOTHING, not by crashing" 1
  check "and the neutered run RAN TO COMPLETION on R-45's diff" 1
  check "and on the synthetic one" 1
  check "and only the PYTHON walk went quiet: the .tf item survives it" 1
  check "and the python surface was DERIVED and empty, not underivable" 1
  check "and the control emits that surface rather than crashing" 1
fi

# =============================================================================
# CASE 5 — noise discipline: what is deliberately NOT a decision point.
# =============================================================================
# A list nobody can work through is a list nobody works through. Python's
# hazard is the DOCSTRING: executable-looking prose that this repo's modules
# use to discuss the exact guards being listed.


# POSITIVELY, not by absence: the `.tf` must still arrive via the table that
# owns it. Written as an absence first -- `grep -q A | grep -q B` -- which
# pipes an empty stream and passes whatever the file says. That is R-56's
# vacuous assertion, reproduced inside R-57's own suite; it is recorded here
# because the next one will be written by someone in the same hurry.
grep -q 'infra.tf' "$SAMPLE_OUT" \
  && check "and a .tf file still reaches the list via its OWN table" 0 \
  || check "and a .tf file still reaches the list via its OWN table" 1




# -----------------------------------------------------------------------------
# WHAT THE TOOL MUST NEVER LIST -- each absence paired with the copy that DOES
# list it, over the SAME run. Written as five `suppressed` calls rather than as
# a negative here and a positive somewhere else: review measured that naming
# the output files per side leaves either half repointable at another run,
# which is R-64's clause (a).
#   * docstring, comment, assignment: a scanner with no noise discipline at all
#     emits every added line, so it must list them.
#   * the tests/data sentinel: nothing emits it while the exclusion holds, so
#     the control is a copy with the exclusion REMOVED.
#   * COULD NOT DERIVE: printed only when the tool cannot READ a file, so the
#     control is a copy whose reader returns None -- which also pins the exact
#     wording CASE 4's negative greps for.
# -----------------------------------------------------------------------------
if [ "$_mutant_built" -eq 0 ]; then
  suppressed "$P_NOISE_DOC"        "a docstring"            "$SANDBOX" "HEAD~1" "HEAD" "$CONTROL"
  suppressed "$P_COMMENT_SENTINEL" "a comment"              "$SANDBOX" "HEAD~1" "HEAD" "$CONTROL"
  suppressed "$P_ASSIGN_SENTINEL"  "a plain assignment"     "$SANDBOX" "HEAD~1" "HEAD" "$CONTROL"
  suppressed "$P_FIXTURE_SENTINEL" "a tests/data fixture"   "$SANDBOX" "HEAD~1" "HEAD" "$UNEXCLUDED"
  suppressed "$P_UNDERIVABLE"      "an underivable file"    "$SANDBOX" "HEAD~1" "HEAD" "$UNDERIVABLE"

  UND_OUT="$WORK/underivable.out"
  ns_run "$UNDERIVABLE" "$SANDBOX" "HEAD~1" "HEAD" > "$UND_OUT"
  _und_rc=$?
  [ "$_und_rc" -ne 0 ] \
    && check "and the run that cannot READ a file fails closed while saying so" 0 \
    || check "and the run that cannot READ a file fails closed while saying so" 1

  # ...and the WORDING CASE 4's negative greps for is the tool's own, asserted
  # here positively. The `suppressed` pairing above proves the absence is a
  # measurement, but it passes the subject as an argument, so a sweep for
  # negative-only strings cannot see the pairing -- and CASE 4's negative is
  # then the only grep naming this wording. Measured: without this line the
  # enumerator flags it, correctly.
  grep -qF "$P_UNDERIVABLE" "$UND_OUT" \
    && check "and that wording is the tool's own, not a string this suite invented" 0 \
    || check "and that wording is the tool's own, not a string this suite invented" 1
else
  for _l in "a docstring" "a comment" "a plain assignment" "a tests/data fixture" \
            "an underivable file"; do
    check "$_l: the real run does NOT emit it" 1
    check "$_l: and the copy that should emit it DOES, so that absence is measured" 1
  done
  check "and the run that cannot READ a file fails closed while saying so" 1
  check "and that wording is the tool's own, not a string this suite invented" 1
fi

# A ZERO return is not a non-zero exit, and `sys.exit(main())` forwards a
# status rather than stating one. Listing either would make the category
# meaningless — three of the sample's returns are `return 0`.
python3 - "$SAMPLE_OUT" <<'ZERO_EOF'
import re, sys
out = open(sys.argv[1]).read()
names = re.findall(r"\[non-zero exit\s*\][^\n]*\n\s*(.+)", out)
bad = [n.strip() for n in names
       if n.strip() in ("return 0", "sys.exit(main())", "round(7)", "noise = round(7)",
                        "sys.exit()", "(lambda status: status)(12)", "return True")]
if bad:
    print("   emitted as non-zero exits: " + ", ".join(repr(b) for b in bad))
    sys.exit(1)
if not names:
    print("   no non-zero exits at all -- the assertion would be vacuous")
    sys.exit(1)
sys.exit(0)
ZERO_EOF
check "a zero return and a forwarded status are not non-zero exits" $?

# And the decision is RECORDED where the scan lives, not only here.
grep -q 'AST' "$NS" \
  && check "and the walk's basis is explained where it lives, not only here" 0 \
  || check "and the walk's basis is explained where it lives, not only here" 1

# =============================================================================
# CASE 6 — every python item carries a locator that resolves.
# =============================================================================
python3 - "$SAMPLE_OUT" "$SANDBOX" <<'LOC_EOF'
import re, sys
out = open(sys.argv[1]).read()
root = sys.argv[2]
locs = re.findall(r"(tests/[A-Za-z0-9_./-]+\.py):(\d+)", out)
if not locs:
    print("   no path:line locator found in the python items")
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
check "every python item carries a path:line locator that resolves" $?

# The locator must point at the line the item was READ FROM. Checked on one
# item whose text is unique in the sample, so the assertion cannot pass by
# landing on a coincidentally similar line.
python3 - "$SAMPLE_OUT" "$SANDBOX" <<'EXACT_EOF'
import re, sys
out = open(sys.argv[1]).read()
root = sys.argv[2]
m = re.search(r"(tests/sample\.py):(\d+)\n\s*(except ValueError.*)", out)
if not m:
    print("   the except-handler item has no locator to check")
    sys.exit(1)
path, line = m.group(1), int(m.group(2))
src = open(f"{root}/{path}").read().split("\n")
target = src[line - 1]
if "except ValueError" not in target:
    print(f"   {path} line {line} is {target!r}, which does not carry the item")
    sys.exit(1)
sys.exit(0)
EXACT_EOF
check "and it points at the line the item was read from" $?

# =============================================================================
# CASE 7 — the contracts the tool already had are not broken by any of this.
# =============================================================================
ns_run "$NS" "$SANDBOX" "HEAD~1" "HEAD" >/dev/null 2>&1
check "the tool still exits 0 on a diff it can read" $?

grep -q 'THREE possible causes' "$SAMPLE_OUT" \
  && check "and still prints the three-causes reminder" 0 \
  || check "and still prints the three-causes reminder" 1

# The shell path must not have been traded for the python one: R-45's measured
# instance is O-04's commit, and its SHOW_RC clause must still arrive.
O04="8acd31d"
if git -C "$SELF_DIR" cat-file -e "$O04^{commit}" 2>/dev/null; then
  O04_OUT="$WORK/o04.out"
  ns_run "$NS" "$SELF_DIR" "$O04~1" "$O04" > "$O04_OUT"
  grep -q 'SHOW_RC' "$O04_OUT" \
    && check "and the shell path R-45 built still answers" 0 \
    || check "and the shell path R-45 built still answers" 1
else
  die "commit $O04 (O-04, R-45's measured instance) is not in this checkout"
fi

# A MODIFIED module, not only an added one — the common case by far.
python3 - "$SANDBOX/tests/sample.py" <<'EDIT_EOF'
import sys
p = sys.argv[1]
src = open(p).read()
frm = "def main():\n    return 0\n"
assert src.count(frm) == 1, src.count(frm)
to = ('def main():\n'
      '    if R57_LATE_GUARD or not R57_ASSIGNMENT_SENTINEL:\n'
      '        return 8\n'
      '    return 0\n')
src = src.replace(frm, to)
# The SECOND line of a two-line clause, and nothing else of that condition.
span = "                       gamma) > 2):\n"
assert src.count(span) == 1, src.count(span)
src = src.replace(span, "                       gamma + 1) > 2):\n")
# A line INSIDE an existing handler's body, leaving its header untouched.
body = "    except (TypeError, OverflowError):\n        parsed = 0\n"
assert src.count(body) == 1, src.count(body)
src = src.replace(body, "    except (TypeError, OverflowError):\n        parsed = 1\n")
open(p, "w").write(src)
EDIT_EOF
git -C "$SANDBOX" add -A
git -C "$SANDBOX" -c commit.gpgsign=false commit -qm "modify sample"
MOD_OUT="$WORK/modified.out"
ns_run "$NS" "$SANDBOX" "HEAD~1" "HEAD" > "$MOD_OUT"
grep -q 'R57_LATE_GUARD' "$MOD_OUT" \
  && check "and a MODIFIED module's new guard reaches the list" 0 \
  || check "and a MODIFIED module's new guard reaches the list" 1

# ONLY the lines the diff ADDED. The sample's own `value is None` guard is
# untouched by the edit above, so a tool that walks the whole file rather than
# the diff would list it here — and every assertion in CASES 1-3 would still
# pass, because the sandbox's first commit added the whole file.
grep -q 'value is None' "$MOD_OUT" \
  && { echo "   an UNCHANGED guard was listed for a modified file"
       check "and an unchanged guard in that module is NOT listed" 1; } \
  || check "and an unchanged guard in that module is NOT listed" 0

grep -q 'except ValueError' "$MOD_OUT" \
  && { echo "   an UNCHANGED handler was listed for a modified file"
       check "and neither is its unchanged except handler" 1; } \
  || check "and neither is its unchanged except handler" 0

# The same contract for the OTHER two categories. A clause-only assertion left
# the return and call paths free to list the whole file, which the battery
# measured rather than argued.


# A clause SPANNING two lines, of which only the SECOND changed. Reached
# through its later line as readily as its first, which is why the touch test
# uses the node's RANGE -- review mutated that range to a single line and the
# suite stayed green, so the rule was asserted by nothing.
grep -q 'gamma + 1' "$MOD_OUT" \
  && check "a multi-line clause is reached through its LATER line" 0 \
  || { echo "   the edited continuation line produced no item:"
       sed -n '1,4p' "$MOD_OUT" | sed 's/^/     /'
       check "a multi-line clause is reached through its LATER line" 1; }


# An edit INSIDE a handler's body is not a new handler. The header line is the
# unit on purpose, and swapping it for the range test left the suite green.

# -----------------------------------------------------------------------------
# AN UNCHANGED GUARD IS NOT RE-LISTED -- and each of those four absences is
# paired with the copy that DOES list it, over the same run. The control is the
# added-lines filter REMOVED, which makes the walk list every guard in the
# file; that is what attributes these absences to the filter rather than to a
# typo or a reworded item.
#
# The filter has TWO spellings and both are neutered in that copy: the
# `_py_touches` helper, and an inline `node.lineno in added` the except-handler
# branch uses because a handler is pinned to its HEADER line. Neutering only
# the first left the handler subject with no control at all -- measured, by
# this positive staying red until both were done.
# -----------------------------------------------------------------------------
if [ "$_mutant_built" -eq 0 ]; then
  suppressed "$P_UNCHANGED_RETURN"  "an unchanged non-zero return" "$SANDBOX" "HEAD~1" "HEAD" "$UNTOUCHED"
  suppressed "$P_UNCHANGED_EXIT"    "an unchanged sys.exit"        "$SANDBOX" "HEAD~1" "HEAD" "$UNTOUCHED"
  suppressed "$P_UNCHANGED_CLAUSE"  "an unchanged sibling clause"  "$SANDBOX" "HEAD~1" "HEAD" "$UNTOUCHED"
  suppressed "$P_UNCHANGED_HANDLER" "an unchanged handler header"  "$SANDBOX" "HEAD~1" "HEAD" "$UNTOUCHED"
else
  for _l in "an unchanged non-zero return" "an unchanged sys.exit" \
            "an unchanged sibling clause" "an unchanged handler header"; do
    check "$_l: the real run does NOT emit it" 1
    check "$_l: and the copy that should emit it DOES, so that absence is measured" 1
  done
fi

# The WORKING-TREE form, which takes its source from disk rather than from a
# rev. Every case above passes a rev pair, so this half of the read was
# unexercised until the tool's own R-30 list said so.
python3 - "$SANDBOX/tests/sample.py" <<'WT_EOF'
import sys
p = sys.argv[1]
src = open(p).read()
frm = "def classify(value, mode):\n"
assert src.count(frm) == 1, src.count(frm)
open(p, "w").write(src.replace(frm, frm + "    if R57_WORKTREE_GUARD:\n        return 11\n"))
WT_EOF
WT_OUT="$WORK/worktree.out"
ns_run "$NS" "$SANDBOX" "HEAD" > "$WT_OUT"
grep -q 'R57_WORKTREE_GUARD' "$WT_OUT" \
  && check "an UNCOMMITTED edit is read from the working tree" 0 \
  || check "an UNCOMMITTED edit is read from the working tree" 1
git -C "$SANDBOX" checkout -q -- tests/sample.py

# A python file the tool CANNOT parse must be reported, not silently skipped —
# silence and "nothing to mutate" must never be the same output, which is the
# whole of R-57.
cat > "$SANDBOX/tests/broken.py" <<'BROKEN_EOF'
def broken(:
    return 9
BROKEN_EOF
git -C "$SANDBOX" add -A
git -C "$SANDBOX" -c commit.gpgsign=false commit -qm "add unparseable"
BROKEN_OUT="$WORK/broken.out"
ns_run "$NS" "$SANDBOX" "HEAD~1" "HEAD" > "$BROKEN_OUT"
_broken_rc=$?
grep -q 'tests/broken.py' "$BROKEN_OUT" \
  && check "a python file that does not parse is NAMED in the output" 0 \
  || check "a python file that does not parse is NAMED in the output" 1

[ "$_broken_rc" -ne 0 ] \
  && check "and the tool fails closed rather than reporting an empty surface" 0 \
  || check "and the tool fails closed rather than reporting an empty surface" 1

# THE SAME TWO PROPERTIES, UNDER CASE 4's NEUTERED MUTANT. This is where the
# mutant's insert POSITION is gated rather than described: it goes after
# `ast.parse`, so silencing the walk does not also silence the parse, and a
# file that cannot be read is still named and still exits non-zero. Move the
# insert before the parse and both of these go red -- which is the whole claim
# the CASE 4 comment makes about the placement.
if [ "$_mutant_built" -eq 0 ]; then
  MUT_BROKEN="$WORK/mutant_broken.out"
  ns_run "$MUTANT" "$SANDBOX" "HEAD~1" "HEAD" > "$MUT_BROKEN"
  _mut_broken_rc=$?

  grep -q 'tests/broken.py' "$MUT_BROKEN" \
    && check "and CASE 4's mutant silences the WALK, not the parse: it still names the file" 0 \
    || check "and CASE 4's mutant silences the WALK, not the parse: it still names the file" 1

  [ "$_mut_broken_rc" -ne 0 ] \
    && check "and still fails closed on it" 0 \
    || check "and still fails closed on it" 1
else
  check "and CASE 4's mutant silences the WALK, not the parse: it still names the file" 1
  check "and still fails closed on it" 1
fi

# And a file whose BYTES cannot be decoded takes the same route. This is the
# fixture that makes `_new_source`'s one remaining handler reachable: deriving
# this item's own R-30 list showed the three it started with could not all be
# reached, which is the finding, not an aside.
printf '# a python file with an undecodable byte: \xff\nX = 1\n' \
  > "$SANDBOX/tests/undecodable.py"
git -C "$SANDBOX" add -A
git -C "$SANDBOX" -c commit.gpgsign=false commit -qm "add undecodable"
UNDEC_OUT="$WORK/undecodable.out"
( cd "$SANDBOX" && python3 "$NS" "HEAD~1" 2>&1 ) > "$UNDEC_OUT"
_undec_rc=$?
grep -q 'tests/undecodable.py' "$UNDEC_OUT" \
  && check "a file whose bytes will not decode is NAMED too" 0 \
  || check "a file whose bytes will not decode is NAMED too" 1

[ "$_undec_rc" -ne 0 ] \
  && check "and it fails closed on the same path" 0 \
  || check "and it fails closed on the same path" 1

# A RANGE passed as a single argument. `git diff` accepts `A..B`, so the tool
# used to take it for one revision, read the python from the WORKING TREE and
# number it from the range -- a shorter list, built from the wrong file, with
# nothing to tell it apart from a correct one.
RANGE_OUT="$WORK/range.out"
( cd "$SELF_DIR" && python3 "$NS" "$R45~1..$R45" 2>&1 ) > "$RANGE_OUT"
_range_rc=$?
[ "$_range_rc" -ne 0 ] \
  && check "a range passed as ONE argument is refused, not guessed at" 0 \
  || check "a range passed as ONE argument is refused, not guessed at" 1

grep -q 'RANGE, not a revision' "$RANGE_OUT" \
  && check "and it says so in words the caller can act on" 0 \
  || check "and it says so in words the caller can act on" 1

# A DELETED file, whose header is `+++ /dev/null`. That is not a header the
# tool failed to read, and treating it as one would turn every deletion into a
# false refusal -- the guard that distinguishes them was asserted by nothing
# until the battery said so.
git -C "$SANDBOX" rm -q tests/broken.py
git -C "$SANDBOX" -c commit.gpgsign=false commit -qm "delete the unparseable file"
DEL_OUT="$WORK/deleted.out"
( cd "$SANDBOX" && python3 "$NS" "HEAD~1" "HEAD" 2>&1 ) > "$DEL_OUT"
_del_rc=$?
grep -q 'header this tool cannot parse' "$DEL_OUT" \
  && { echo "   a deletion was reported as an unreadable header:"
       sed -n '1,4p' "$DEL_OUT" | sed 's/^/     /'
       check "a DELETED file is not mistaken for an unreadable header" 1; } \
  || check "a DELETED file is not mistaken for an unreadable header" 0

[ "$_del_rc" -eq 0 ] \
  && check "and a diff that only deletes still exits 0" 0 \
  || check "and a diff that only deletes still exits 0" 1

# A path git QUOTES in the diff header. The header pattern cannot read it, and
# before this the parser simply kept the previous file selected -- review
# measured an item attributed to a file that line never belonged to.
printf 'A = 1\nif A:\n    pass\n' > "$SANDBOX/tests/caf\303\251.py"
git -C "$SANDBOX" add -A
git -C "$SANDBOX" -c commit.gpgsign=false commit -qm "add quoted path"
QUOTED_OUT="$WORK/quoted.out"
( cd "$SANDBOX" && python3 "$NS" "HEAD~1" "HEAD" 2>&1 ) > "$QUOTED_OUT"
_quoted_rc=$?
grep -q 'header this tool cannot parse' "$QUOTED_OUT" \
  && check "a quoted diff header is NAMED rather than silently mis-attributed" 0 \
  || check "a quoted diff header is NAMED rather than silently mis-attributed" 1

[ "$_quoted_rc" -ne 0 ] \
  && check "and it fails closed like every other thing it cannot read" 0 \
  || check "and it fails closed like every other thing it cannot read" 1

# The .tf surface still works — this item must not have traded one language for
# another.
TF_OUT="$WORK/tf.out"
ns_run "$NS" "$SELF_DIR" "HEAD~1" "HEAD" > "$TF_OUT" 2>&1
grep -qE '^new_surface: ([0-9]+ item\(s\)|no new falsifiable surface)' "$TF_OUT" \
  && check "and the .tf path still answers in its own format" 0 \
  || check "and the .tf path still answers in its own format" 1

echo
echo "test_r57_python_surface: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
