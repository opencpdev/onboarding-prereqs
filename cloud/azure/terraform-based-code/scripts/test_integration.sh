#!/usr/bin/env bash
# =============================================================================
# scripts/test_integration.sh — the `test:integration` task (M-05, PRD §14 T3).
#
# T3 is the Terratest layer: real `terraform apply` against a real Azure
# subscription. PRD.md:339 is explicit that it needs live credentials and a
# scratch subscription, and PRD §14 T9 gates it SEPARATELY from `task test`
# for that reason — the fast PR gate must not depend on Azure.
#
# WHY THE OPT-IN IS AN EXPLICIT REFUSAL RATHER THAN A SKIP: this task creates
# and destroys billable Azure resources. If it merely skipped when unset, then
# a CI pipeline that ran `task test:integration` with a misspelled variable
# would go green having tested nothing, and the green would be read as
# "integration coverage passed". A non-zero refusal cannot be misread. The
# opt-in is a deliberate speed bump, not a configuration step.
#
# The distinction the two exits encode:
#   - NOT OPTED IN            -> exit 1. Nothing ran, and the operator must
#                                know that.
#   - opted in, no Go tests   -> exit 0 with a loud skip. Nothing ran, but
#                                that is the CORRECT state of the tree until
#                                the Terratest layer (PRD §14 T3) lands;
#                                failing here would block the pipeline on work
#                                that is not broken. So it is stated in full
#                                rather than being silent. Read the skip text:
#                                that layer is NOT currently owned by any
#                                Tracker row, so "until T3 lands" is a PRD
#                                commitment, not a scheduled item.
#
# Usage:  RUN_INTEGRATION=1 bash scripts/test_integration.sh
# =============================================================================
set -uo pipefail

_src_dir="${BASH_SOURCE[0]%/*}"
[ "$_src_dir" = "${BASH_SOURCE[0]}" ] && _src_dir="."
PROJECT_DIR="$(cd "$_src_dir/.." && pwd)" || {
  echo "test:integration: cannot resolve the project directory from '${BASH_SOURCE[0]}'" >&2
  exit 2
}
cd "$PROJECT_DIR" || exit 2

TERRATEST_DIR="tests/terratest"
GO_TIMEOUT="${INTEGRATION_TIMEOUT:-90m}"

# ---- the opt-in gate --------------------------------------------------------
if [ "${RUN_INTEGRATION:-}" != "1" ]; then
  echo "test:integration: REFUSING to run — RUN_INTEGRATION is not set to 1." >&2
  echo "  This layer (PRD §14 T3) runs a REAL 'terraform apply' against a real" >&2
  echo "  Azure subscription: it needs live credentials, creates billable" >&2
  echo "  resources, and must only ever point at a scratch subscription." >&2
  echo "  It is gated separately from 'task test' so the fast gate never" >&2
  echo "  depends on Azure (PRD §14 T9)." >&2
  echo >&2
  echo "  To run it deliberately:" >&2
  echo "    az login && az account set --subscription <scratch-subscription-id>" >&2
  echo "    RUN_INTEGRATION=1 task test:integration" >&2
  echo >&2
  echo "  For the credential-free gate instead:  task test" >&2
  exit 1
fi

echo "test:integration: RUN_INTEGRATION=1 — the Terratest layer is ENABLED."
echo "test:integration: this applies real Azure resources; ensure the active"
echo "                  subscription is a scratch one (az account show)."

# ---- is there anything to run? ---------------------------------------------
# Globs rather than `find`, so this script shells out to nothing but `go`:
# its own suite runs it on a stub-only PATH (see scripts/test.sh's note), where
# every external utility has to be symlinked in or fail invisibly.
# `globstar` covers subpackages; `nullglob` makes a no-match expand to nothing
# instead of to the literal pattern, which would otherwise be counted as a file.
# ONE glob, not two: `**` matches ZERO path components as well as many, so
# `**/*_test.go` already covers the top level. Pairing it with
# `"$TERRATEST_DIR"/*_test.go` double-counted every top-level file — measured
# reporting 3 files for 2. A derived number printed wrongly is the same defect
# class R-30 polices in comments and tracker rows, so the count is now asserted
# against a fixture with one top-level and one nested file.
shopt -s nullglob globstar
GO_TESTS=("$TERRATEST_DIR"/**/*_test.go)
shopt -u nullglob globstar

if [ "${#GO_TESTS[@]}" -eq 0 ]; then
  echo
  echo "test:integration: SKIPPED — no Go tests found under $TERRATEST_DIR/."
  echo "  Nothing was applied and nothing was verified — do NOT read this"
  echo "  exit 0 as integration coverage having passed."
  echo "  The suite this task runs is PRD §14 T3 (PRD.md:331), the Terratest"
  echo "  layer. NOTE: 'T3' is a PRD LAYER LABEL, not a Tracker item — the"
  echo "  Tracker's ID space is A-01..O-08 and contains no T rows, and no"
  echo "  Tracker ROW adds tests/terratest/*_test.go: the only rows that"
  echo "  mention Terratest are A-03 (which creates the empty directory),"
  echo "  M-02 and M-05. So until an item is scheduled to own it, this task"
  echo "  will keep exiting 0."
  echo "  The acceptance criteria are worded differently and it matters:"
  echo "  PRD §18 AC-1 (PRD.md:380) asks that 'test:integration' be"
  echo "  'documented/runnable', which this task arguably satisfies today;"
  echo "  Tracker.md:249 restates AC-1 as 'terratest runnable', which needs"
  echo "  actual *_test.go files and so has no owner."
  exit 0
fi
echo "test:integration: found ${#GO_TESTS[@]} Go test file(s) under $TERRATEST_DIR/"

# ---- the toolchain ---------------------------------------------------------
# Checked only once there is something to run: a machine with no Go toolchain
# is perfectly fine while T3 has not landed, and failing on it then would make
# this task red on a correct tree.
if ! command -v go >/dev/null 2>&1; then
  echo "test:integration: FAILED — Go tests are present but 'go' is not on PATH." >&2
  echo "  install the Go toolchain (https://go.dev/dl/) and re-run." >&2
  echo "  'task install' downloads the Terratest module deps once go exists." >&2
  exit 1
fi
echo "test:integration: using go ($(command -v go))"

# ---- run --------------------------------------------------------------------
# Output is STREAMED, not captured: a Terratest run takes tens of minutes and
# an operator watching a real apply needs to see it happen. Capturing it would
# also risk swallowing the failure detail, which is the one thing this layer
# exists to surface.
echo "test:integration: cd $TERRATEST_DIR && go test ./... -v -timeout $GO_TIMEOUT"
(cd "$TERRATEST_DIR" && go test ./... -v -timeout "$GO_TIMEOUT")
rc=$?
if [ "$rc" -ne 0 ]; then
  echo "test:integration: FAILED — go test reported failures (exit $rc); see above." >&2
  echo "  Real resources may still exist if a test aborted before its deferred" >&2
  echo "  destroy ran — check the scratch subscription before re-running." >&2
  exit 1
fi
echo "test:integration: PASSED — the Terratest layer is green."
