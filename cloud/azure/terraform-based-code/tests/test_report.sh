#!/usr/bin/env bash
# =============================================================================
# tests/test_report.sh — golden-file test for scripts/report.sh (D-04):
# asserts the JSON section is valid JSON matching the sample fixture, the
# table section renders with sensitive values masked, and the empty-outputs
# edge case is handled gracefully.
#
# Usage: bash tests/test_report.sh
# =============================================================================
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FIXTURE="${SELF_DIR}/tests/data/sample_terraform_output.json"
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

OUTPUT="$(bash "$REPORT" "$FIXTURE")"

# ---- JSON section: everything before the first blank line ------------------
JSON_SECTION="$(printf '%s\n' "$OUTPUT" | sed -n '1,/^$/{/^$/!p}')"
check "JSON section is valid JSON" \
  "$(printf '%s' "$JSON_SECTION" | jq empty >/dev/null 2>&1; echo $?)"
check "JSON section matches the fixture structurally" \
  "$(printf '%s' "$JSON_SECTION" | jq -e --slurpfile orig "$FIXTURE" '. == $orig[0]' >/dev/null 2>&1; echo $?)"

# ---- table section -----------------------------------------------------------
TABLE_SECTION="$(printf '%s\n' "$OUTPUT" | sed -n '/^$/,$p' | tail -n +2)"
check "table has a header row naming NAME/VALUE/SENSITIVE" \
  "$(printf '%s' "$TABLE_SECTION" | head -1 | grep -qi "NAME" \
     && printf '%s' "$TABLE_SECTION" | head -1 | grep -qi "VALUE" \
     && printf '%s' "$TABLE_SECTION" | head -1 | grep -qi "SENSITIVE"; echo $?)"
check "table shows the non-sensitive rg_name value" \
  "$(printf '%s' "$TABLE_SECTION" | grep -q "opencp-dev-control-plane-opencp"; echo $?)"
check "table masks the sensitive value (real value absent)" \
  "$(! printf '%s' "$TABLE_SECTION" | grep -q "11111111-2222-3333-4444-555555555555"; echo $?)"
check "table shows the <sensitive> placeholder" \
  "$(printf '%s' "$TABLE_SECTION" | grep -q "<sensitive>"; echo $?)"

# ---- empty outputs edge case -------------------------------------------------
EMPTY_OUTPUT="$(echo '{}' | bash "$REPORT")"
check "empty outputs handled gracefully ((no outputs), not an error)" \
  "$(printf '%s' "$EMPTY_OUTPUT" | grep -qi "no outputs"; echo $?)"

echo
echo "---------------------------------------------"
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
