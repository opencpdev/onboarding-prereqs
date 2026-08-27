#!/usr/bin/env bash
# =============================================================================
# tests/test_report.sh — golden-file test for scripts/report.sh (D-04, and
# R-09/Epic-A-I-fixes: strengthened from structural jq-equality + targeted
# greps into a TRUE golden-file diff — the retrospective audit found the
# original version re-derived its expected values from the same input
# fixture it was checking against, rather than comparing byte-for-byte
# against a separately committed, human-reviewed expected output).
#
# tests/data/sample_terraform_output.expected and
# tests/data/empty_terraform_output.expected are the exact, committed,
# byte-for-byte expected output of `scripts/report.sh` given
# tests/data/sample_terraform_output.json and `{}` respectively — captured
# once from a manually-reviewed-correct run and diffed against on every test
# run thereafter. Any change to report.sh's output format, masking logic, or
# the empty-outputs message will now fail this test unless the golden files
# are deliberately regenerated and re-reviewed.
#
# Usage: bash tests/test_report.sh
# =============================================================================
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FIXTURE="${SELF_DIR}/tests/data/sample_terraform_output.json"
EXPECTED="${SELF_DIR}/tests/data/sample_terraform_output.expected"
EMPTY_EXPECTED="${SELF_DIR}/tests/data/empty_terraform_output.expected"
REPORT="${SELF_DIR}/scripts/report.sh"

pass=0
fail=0
check() {
  local desc="$1" result="$2"
  if [ "$result" -eq 0 ]; then
    echo "PASS: $desc"
    pass=$((pass + 1))
  else
    echo "FAIL: $desc"
    fail=$((fail + 1))
  fi
}

# ---- golden-file diff: sample fixture ---------------------------------------
ACTUAL="$(bash "$REPORT" "$FIXTURE")"
DIFF_OUTPUT="$(diff <(printf '%s\n' "$ACTUAL") "$EXPECTED" 2>&1)"
if [ -z "$DIFF_OUTPUT" ]; then
  check "output matches tests/data/sample_terraform_output.expected byte-for-byte" 0
else
  echo "$DIFF_OUTPUT"
  check "output matches tests/data/sample_terraform_output.expected byte-for-byte" 1
fi

# Note: no separate "sensitive value masked" grep-check here (an earlier
# draft of this rewrite had a broken one — see memory) — report.sh's own
# documented behavior (scripts/report.sh header comment) is that ONLY the
# table section masks sensitive values; the JSON section is a verbatim
# pass-through and legitimately contains the real value. The golden-file
# diff above already covers both sections exactly as they should look,
# including the table's masking and the JSON's unmasked pass-through — a
# whole-output grep for "value absent" would be actively wrong, not just
# redundant, since it would fail against CORRECT output.

# ---- golden-file diff: empty outputs edge case ------------------------------
EMPTY_ACTUAL="$(echo '{}' | bash "$REPORT")"
EMPTY_DIFF="$(diff <(printf '%s\n' "$EMPTY_ACTUAL") "$EMPTY_EXPECTED" 2>&1)"
if [ -z "$EMPTY_DIFF" ]; then
  check "empty-outputs output matches tests/data/empty_terraform_output.expected byte-for-byte" 0
else
  echo "$EMPTY_DIFF"
  check "empty-outputs output matches tests/data/empty_terraform_output.expected byte-for-byte" 1
fi

echo
echo "---------------------------------------------"
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
