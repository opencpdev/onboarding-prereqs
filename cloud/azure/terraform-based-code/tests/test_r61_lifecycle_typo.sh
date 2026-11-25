#!/usr/bin/env bash
# =============================================================================
# tests/test_r61_lifecycle_typo.sh — keeps tests/lifecycle_typo_battery.py
# POINTED AT SOMETHING (R-61).
#
# The battery itself is NOT run here. It copies the whole tree to a temporary
# directory and runs the full `terraform test` six times in that copy, which
# belongs in an on-demand battery rather than in the suite the whole tree runs
# — the same reason `mutation_sweep.py` is deliberately not wired into a gate.
# Its run is recorded by log path. (It mutated the tracked `validation.tf` in
# place until review pointed out that any concurrent run in this tree would
# then read a mutated file — which is exactly how the byte-identity assertion
# in tests/test_n05_idempotency.sh was reddened on the previous item.)
#
# WHAT IS CHEAP AND IS WIRED: whether the battery's mutation sites still EXIST.
# A battery whose anchors have drifted does not fail — it silently measures
# nothing, which is the shape four items of this backlog have now closed. If
# `_lifecycle_requires` is reformatted, an edge is renamed, or the guard's
# message is reworded, this goes red here instead of being discovered the next
# time somebody runs the battery by hand and reads a comfortable number.
#
# Usage: bash tests/test_r61_lifecycle_typo.sh
# =============================================================================
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BATTERY="$SELF_DIR/tests/lifecycle_typo_battery.py"

pass=0
fail=0
check() {
  local desc="$1" result="$2"
  if [ "$result" -eq 0 ]; then echo "PASS: $desc"; pass=$((pass + 1))
  else echo "FAIL: $desc"; fail=$((fail + 1)); fi
}
die() { echo "FATAL: $*" >&2; exit 99; }

[ -r "$BATTERY" ] || die "the battery is missing: $BATTERY"
command -v python3 >/dev/null 2>&1 || die "python3 is not on PATH"

ANCHOR_OUT="$(cd "$SELF_DIR" && python3 "$BATTERY" --check-anchors 2>&1)"
_anchor_rc=$?

[ "$_anchor_rc" -eq 0 ] \
  && check "every mutation site the battery edits still exists in validation.tf" 0 \
  || { printf '%s\n' "$ANCHOR_OUT" | sed 's/^/     /'
       check "every mutation site the battery edits still exists in validation.tf" 1; }

# ...and it must have CHECKED something. A truncated tool exits 0 printing
# nothing, which reads exactly like a clean answer.
case "$ANCHOR_OUT" in
  *"--check-anchors: 0 missing"*) check "and it says so, rather than exiting 0 silently" 0 ;;
  *) check "and it says so, rather than exiting 0 silently" 1 ;;
esac

# The guard this whole item is about must still BE a precondition. Deleting it
# is the one outcome the operator ruled out (2026-11-21), and the battery would
# report every mutation as uncaught rather than as a missing guard.
grep -q 'resource "terraform_data" "v_lifecycle_unknown_levels"' "$SELF_DIR/validation.tf" \
  && check "and the guard it proves is still in validation.tf" 0 \
  || check "and the guard it proves is still in validation.tf" 1

grep -q 'length(local._lifecycle_unknown_levels) == 0' "$SELF_DIR/validation.tf" \
  && check "and still asserts the set is empty, not merely present" 0 \
  || check "and still asserts the set is empty, not merely present" 1

echo
echo "test_r61_lifecycle_typo: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
