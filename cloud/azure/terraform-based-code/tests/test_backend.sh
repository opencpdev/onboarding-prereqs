#!/usr/bin/env bash
# =============================================================================
# tests/test_backend.sh — native/shell test for Epic C (C-04): asserts the
# `init` task's backend-config assembly (azurerm + local) and its
# unsupported-type rejection (DL-T2), plus `backend:bootstrap`'s no-op path
# and its azurerm arg extraction (R-6).
#
# Runs against an isolated tmp copy of this project — never touches the real
# backend.tf or any real Azure resource. Requires: terraform, task, yq (all
# in the dev container). Does NOT require `az login` to pass — the azurerm
# cases are asserted only up to what's verifiable without real Azure
# credentials (backend.tf regeneration, arg/value extraction); the actual
# network call to Azure is expected to fail in an unauthenticated environment
# and that failure is NOT treated as a test failure here.
#
# Usage: bash tests/test_backend.sh
# =============================================================================
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMPDIR="$(mktemp -d)"
trap 'rm -rf "$TMPDIR"' EXIT

cp -r "$SELF_DIR"/. "$TMPDIR"/ 2>/dev/null || true
rm -rf "$TMPDIR/.terraform" "$TMPDIR/tests/data/.terraform" 2>/dev/null || true
cd "$TMPDIR"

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
grep_check() {
  local desc="$1" pattern="$2" file="$3"
  if grep -qi "$pattern" "$file" 2>/dev/null; then
    echo "PASS: $desc"
    pass=$((pass + 1))
  else
    echo "FAIL: $desc (pattern \"$pattern\" not found in $file)"
    fail=$((fail + 1))
  fi
}

# ---- init: local backend, end-to-end (fully achievable, no Azure needed) ---
task init INPUT=inputs/input.minimal.yaml >init_local.log 2>&1
check "init(local) exits 0" $?
grep_check "init(local) regenerates backend.tf to type=local" 'backend "local" {}' backend.tf

# ---- init: azurerm arg assembly (backend.tf is written BEFORE the real
#      terraform call, so this is checkable even without Azure credentials) --
task init INPUT=inputs/input.example.yaml >init_azurerm.log 2>&1 || true
grep_check "init(azurerm) regenerates backend.tf to type=azurerm" 'backend "azurerm" {}' backend.tf

# ---- init: unsupported backend.type rejected cleanly (DL-T2) ---------------
sed 's/^  type: azurerm.*/  type: pg/' inputs/input.example.yaml >bad_backend.yaml
task init INPUT=bad_backend.yaml >init_bad.log 2>&1
init_bad_rc=$?
check "init(pg) fails" $([ "$init_bad_rc" -ne 0 ]; echo $?)
grep_check "init(pg) error names the unsupported backend type" "unsupported backend.type" init_bad.log

# ---- backend:bootstrap: no-op for a non-azurerm backend ---------------------
task backend:bootstrap INPUT=inputs/input.minimal.yaml >bootstrap_local.log 2>&1
check "backend:bootstrap(local) exits 0" $?
grep_check "backend:bootstrap(local) is a documented no-op" "nothing to bootstrap" bootstrap_local.log

# ---- backend:bootstrap: azurerm value extraction (yq), pre-Azure-call ------
task backend:bootstrap INPUT=inputs/input.example.yaml >bootstrap_azurerm.log 2>&1 || true
grep_check "backend:bootstrap(azurerm) extracts rg/sa/container/location correctly" \
  "rg=opencp-dev-tfstate-rg sa=opencpdevtfstate container=tf-state" bootstrap_azurerm.log

echo
echo "---------------------------------------------"
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
