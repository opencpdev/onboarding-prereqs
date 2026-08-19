#!/usr/bin/env bash
# =============================================================================
# scripts/report.sh — terraform output -json -> {JSON, aligned table} (D-03,
# DL-13, PRD §10 U3). Same "JSON first, then table" convention as the prior
# Bash tool. The JSON section is a verbatim, pretty-printed pass-through of
# the input (terraform output -json itself doesn't mask sensitive values
# either); the table section masks sensitive values as <sensitive> for safe,
# readable operator output.
#
# Usage:
#   terraform output -json | bash scripts/report.sh
#   bash scripts/report.sh path/to/output.json
# =============================================================================
set -euo pipefail

if [ "${1:-}" != "" ]; then
  INPUT="$(cat "$1")"
else
  INPUT="$(cat)"
fi

# ---- JSON section (verbatim pretty-print pass-through) ---------------------
echo "$INPUT" | jq '.'

echo

# ---- table section (sensitive values masked) --------------------------------
NAMES="$(echo "$INPUT" | jq -r 'keys[]')"
if [ -z "$NAMES" ]; then
  echo "(no outputs)"
  exit 0
fi

{
  printf 'NAME\tVALUE\tSENSITIVE\n'
  echo "$INPUT" | jq -r '
    to_entries[]
    | [.key, (if .value.sensitive then "<sensitive>" else (.value.value | tostring) end), (.value.sensitive | tostring)]
    | @tsv
  '
} | column -t -s $'\t'
