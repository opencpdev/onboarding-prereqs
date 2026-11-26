#!/usr/bin/env bash
# =============================================================================
# tests/test_r44_enumerator.sh — the egress-spelling enumerator is AUTOMATED
# (R-44), to the extent that automating it is honest.
#
# THE SHAPE OF THE PROBLEM THIS SUITE CLOSES. `tests/enumerate_egress_spellings.py`
# exists because a figure — "22 of 240 configurations derive the wrong
# `outbound_type`" — was the sole evidence for deferring a real defect, was
# copied into roughly a hundred committed files, and had been produced ONCE in
# a terminal by a reviewer with nothing in the repo able to reproduce it. The
# script fixed the reproducibility half. It did not fix the OTHER half: the
# figures it printed were then copied into the fixtures by hand, and went stale
# there — in every fixture at once, twice, each time inside the very commit
# that changed the axes. R-44's operator decision (2026-11-11) was to confirm
# the script AND automate it. This suite is the automation.
#
# WHAT CAN AND CANNOT BE GATED, stated plainly because the gap is the decision.
# The ENUMERATION cannot run here: it builds a scratch workspace, downloads
# providers and spawns one `terraform console` per row, which is measured in
# HOURS and fails closed in a bare clone. Wiring that into `task test` buys a
# gate that is disabled within a week. So it lives behind `task enum:egress`,
# and what runs on every commit is:
#   * the script's ORACLE, offline, under a second (its `--selftest`);
#   * proof that the oracle's own green can go red (CASE 2) — a selftest that
#     cannot fail is the same confident zero in a smaller package;
#   * the recorded decision itself (CASE 3), so "not in `task test`" stays a
#     decision rather than becoming an accident;
#   * and the staleness class, closed for good (CASE 4): nothing in the tree
#     may hardcode a figure from the enumerator's output again.
#
# CASE 4 EXEMPTS TWO FILES AND THE REASON IS NOT CONVENIENCE. `tracker-status.md`
# and `reviewer-agent-first-synthesis-items-tracker.md` are DATED RECORDS of
# past measurements, and a record's figure is the record — editing a number
# inside a preserved history falsifies the history rather than correcting it
# (CLAUDE.md makes the same call about its own retired paragraphs). Everything
# a reader consults as CURRENT truth — fixtures, inputs, HCL, the guide, the
# script itself — is in scope.
#
# CASES: 1-5 — see the banners below; check_refs.py asserts the banners equal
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

ENUM="$SELF_DIR/tests/enumerate_egress_spellings.py"
[ -r "$ENUM" ] || die "the enumerator is missing: $ENUM"
command -v python3 >/dev/null 2>&1 || die "python3 is not on PATH"

# =============================================================================
# CASE 1 — the oracle passes its own selftest.
# =============================================================================
OUT="$(python3 "$ENUM" --selftest 2>&1)"; RC=$?
[ "$RC" -eq 0 ] \
  && check "the enumerator passes --selftest" 0 \
  || { echo "$OUT"; check "the enumerator passes --selftest" 1; }
case "$OUT" in
  *"cases passed"*) check "--selftest reports how many cases it ran" 0 ;;
  *)                check "--selftest reports how many cases it ran" 1 ;;
esac

# =============================================================================
# CASE 2 — and that pass is FALSIFIABLE. Each mutation breaks one arm of the
# oracle in a COPY; the real file is never touched. The first is the one the
# script's own docstring warns about: `AUTHORED=A` has to DELETE a key that
# valid.yaml ships, and reversing it makes the absent arm silently measure the
# loadBalancer arm — a difference no count would ever show.
# =============================================================================
mkdir -p "$WORK/data"
cp "$SELF_DIR/tests/data/valid.yaml" "$WORK/data/valid.yaml" \
  || die "cannot stage the base fixture"
# An anchor that matches twice mutates something other than what the case
# names, and `grep -c -F` cannot do that check: with a multi-line pattern it
# counts LINES matching ANY line of the pattern, which reads as 2 for a
# two-line anchor occurring exactly once (measured while writing this suite,
# where it scored a real mutation as a duplicate anchor). Python counts the
# occurrence, writes the mutant, and refuses to write one that changed nothing.
mutate_and_run() {
  local desc="$1" from="$2" to="$3"
  rm -f "$WORK/mutant.py"
  if FROM="$from" TO="$to" python3 - "$ENUM" "$WORK/mutant.py" <<'PY'
import os, sys
src = open(sys.argv[1]).read()
frm = os.environ["FROM"]
if src.count(frm) != 1:
    sys.stderr.write("anchor occurs %d time(s)\n" % src.count(frm))
    sys.exit(1)
out = src.replace(frm, os.environ["TO"])
if out == src:
    sys.stderr.write("the mutation did not land\n")
    sys.exit(1)
open(sys.argv[2], "w").write(out)
PY
  then
    check "mutation anchor is unique ($desc)" 0
  else
    check "mutation anchor is unique ($desc)" 1
    return
  fi
  [ -s "$WORK/mutant.py" ] || die "the mutant was not written ($desc)"
  python3 "$WORK/mutant.py" --selftest >/dev/null 2>&1
  [ $? -ne 0 ] \
    && check "--selftest goes RED when $desc" 0 \
    || check "--selftest goes RED when $desc" 1
}
mutate_and_run "the authored-absent arm stops deleting the shipped key" \
  'body = [l for l in lines[s + 1:e] if not l.startswith("  outboundType")]' \
  'body = [l for l in lines[s + 1:e]]'
mutate_and_run "an UNSTATED deployed collapses to false" \
  '    if DEPLOYED[p_key] is None:
        return None' \
  '    if DEPLOYED[p_key] is None:
        return False'
mutate_and_run "deployed is written without a lifecycle block" \
  'if DEPLOYED[p_key] is not None and LIFECYCLE[l_key] is not None:' \
  'if DEPLOYED[p_key] is not None:'

# =============================================================================
# CASE 3 — the recorded decision, pinned in both directions. `task enum:egress`
# must EXIST and run the enumerator; `task test` must NOT, because an
# hours-long provider-downloading gate on every commit is a gate that gets
# switched off. If a later change wires it in, this fails and the decision is
# re-taken deliberately rather than drifted into.
# =============================================================================
TASKFILE="$SELF_DIR/Taskfile.yml"
TF_SRC="$(cat "$TASKFILE")"
case "$TF_SRC" in
  *"  enum:egress:"*) check "Taskfile defines the enum:egress task" 0 ;;
  *)                  check "Taskfile defines the enum:egress task" 1 ;;
esac
case "$TF_SRC" in
  *"python3 tests/enumerate_egress_spellings.py"*)
      check "enum:egress runs the enumerator" 0 ;;
  *)  check "enum:egress runs the enumerator" 1 ;;
esac
# BOUND ONCE, READ TWICE (R-65). The `case` above reads the Taskfile through a
# glob, which this repo's enumerator cannot see at all -- so the only recorded
# use of this name was the ABSENCE assertion below, which would pass against an
# unreadable scripts/test.sh and against a typo in the name itself. This
# requires the Taskfile to carry the very string, so the pair has both
# directions and one spelling.
P_ENUM_CALL='enumerate_egress_spellings'
grep -qF "$P_ENUM_CALL" "$TASKFILE" \
  && check "the Taskfile DOES name the enumerator (the control for the absence below)" 0 \
  || check "the Taskfile DOES name the enumerator (the control for the absence below)" 1
if grep -q -F "$P_ENUM_CALL" "$SELF_DIR/scripts/test.sh"; then
  check "the test pipeline does NOT run the enumeration" 1
else
  check "the test pipeline does NOT run the enumeration" 0
fi
# Every ENUM_MUTATE hook the Taskfile advertises must exist in the script. A
# documented hook that no longer exists is an instruction that silently does
# nothing, and the script only aborts on a missing ANCHOR, not a missing name.
HOOKS_OK=0
for h in $(printf '%s\n' "$TF_SRC" | grep -o 'ENUM_MUTATE=[a-z_]*' | sort -u | sed 's/^ENUM_MUTATE=//'); do
  grep -q -F "\"ENUM_MUTATE\") == \"$h\"" "$ENUM" || HOOKS_OK=1
done
[ -n "$(printf '%s\n' "$TF_SRC" | grep -o 'ENUM_MUTATE=[a-z_]*')" ] || HOOKS_OK=1
check "every ENUM_MUTATE hook the Taskfile names exists in the script" "$HOOKS_OK"

# =============================================================================
# CASE 4 — NO TRACKED FILE HARDCODES A FIGURE FROM THE ENUMERATOR'S OUTPUT.
# This is the staleness class itself, not an instance of it: the counts went
# stale in every fixture at once, twice, and no gate could see it because a
# stale number is valid YAML and valid English. The patterns are the script's
# OWN output vocabulary, so a figure can only trip them by having been copied
# out of a run. THE LIMIT, stated rather than implied: a figure PARAPHRASED
# instead of copied ("...and reports 96") trips no pattern here. What this
# enforces is "do not copy the output into the tree", which is the form that
# actually spread; the rest is on the author and the reviewer.
# =============================================================================
cd "$SELF_DIR" || die "cannot cd to the project root"
FIGS="$WORK/figs.txt"
: > "$FIGS"
while IFS= read -r f; do
  case "$f" in
    tracker-status.md|reviewer-agent-first-synthesis-items-tracker.md) continue ;;
    tests/test_r44_enumerator.sh) continue ;;
  esac
  [ -r "$f" ] || continue
  grep -nE 'enumerated [0-9]+ configuration|[0-9]+ EVALUATED|[0-9]+ ABORTED|WRONG: [0-9]|[0-9]+ enumerated,' \
    -- "$f" | sed "s|^|$f:|" >> "$FIGS"
done < <(git ls-files)
if [ -s "$FIGS" ]; then
  echo "    tracked files quoting the enumerator's output:"
  sed -n '1,12p' "$FIGS" | sed 's/^/      /'
  echo "      ($(wc -l < "$FIGS") line(s) in $(cut -d: -f1 "$FIGS" | sort -u | wc -l) file(s))"
  check "no tracked file hardcodes a figure from the enumerator" 1
else
  check "no tracked file hardcodes a figure from the enumerator" 0
fi
# ...and the scan is not vacuous: a planted figure must be FOUND. Without this,
# a regex that stopped matching reads exactly like a clean tree.
PLANT="$WORK/planted.yaml"
printf '# 999 enumerated, 999 EVALUATED, 0 ABORTED, 0 wrong.\n' > "$PLANT"
grep -qE 'enumerated [0-9]+ configuration|[0-9]+ EVALUATED|[0-9]+ ABORTED|WRONG: [0-9]|[0-9]+ enumerated,' \
  -- "$PLANT" \
  && check "the figure scan finds a planted figure" 0 \
  || check "the figure scan finds a planted figure" 1

# =============================================================================
# CASE 5 — the enumerator still fails closed on an unevaluable row. This is the
# property that made every earlier figure worthless: `WRONG` of zero was once
# printed over a run in which every single row had ABORTed, because the root
# backend is azurerm and uninitialised. The exit is asserted here rather than
# trusted, without running the enumeration itself.
# =============================================================================
ENUM_SRC="$(cat "$ENUM")"
case "$ENUM_SRC" in
  *'if aborted:'*) check "the enumerator branches on aborted rows" 0 ;;
  *)               check "the enumerator branches on aborted rows" 1 ;;
esac
case "$ENUM_SRC" in
  *'WRONG count below is MEANINGLESS'*)
      check "it says so rather than printing a number" 0 ;;
  *)  check "it says so rather than printing a number" 1 ;;
esac
printf '%s\n' "$ENUM_SRC" | awk '/if aborted:/{f=1} f&&/sys.exit\(2\)/{found=1} END{exit !found}' \
  && check "and exits non-zero instead of reporting a clean sweep" 0 \
  || check "and exits non-zero instead of reporting a clean sweep" 1

# =============================================================================
echo
echo "test_r44_enumerator: $pass passed, $fail failed"
[ "$fail" -eq 0 ] || exit 1
