#!/usr/bin/env bash
# =============================================================================
# Run every hook's and helper's --selftest. One command, one verdict.
#
# Use it after ANY edit to .claude/. A hook that silently stopped working looks
# exactly like a hook that was never wired -- and this repo has already shipped
# months of work believing in hooks that a managed policy had disabled. Run
# `/hooks` to confirm they are LOADED; run this to confirm they WORK.
#
# Exit 0 only if every suite passes.
# =============================================================================
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$here/.."
targets=(
  "$root/bin/bg.sh"
  "$here/ledger.sh"
  "$here/inject-state.sh"
  "$here/check-claims.sh"
  "$here/no-process-polling.sh"
)
fail=0 ran=0
for t in "${targets[@]}"; do
  name="$(basename "$t")"
  if [ ! -x "$t" ]; then printf '!! %-24s MISSING or not executable\n' "$name"; fail=1; continue; fi
  if ! grep -q -- '--selftest' "$t" 2>/dev/null; then printf '-- %-24s no selftest, skipped\n' "$name"; continue; fi
  ran=$((ran+1))
  out="$("$t" --selftest 2>&1)"; rc=$?
  summary="$(printf '%s\n' "$out" | grep -E 'selftest: |[0-9]+/[0-9]+' | tail -1)"
  if [ "$rc" -eq 0 ]; then printf 'ok %-24s %s\n' "$name" "${summary:-passed}"
  else printf '!! %-24s %s\n' "$name" "${summary:-FAILED}"; printf '%s\n' "$out" | sed -n 's/^\(  FAIL .*\)/     \1/p'; fail=1; fi
done
printf -- '---\n%d suites run; %s\n' "$ran" "$([ "$fail" -eq 0 ] && echo 'ALL PASS' || echo 'FAILURES ABOVE')"
exit "$fail"
