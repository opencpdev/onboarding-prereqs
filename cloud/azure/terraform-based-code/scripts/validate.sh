#!/usr/bin/env bash
# =============================================================================
# scripts/validate.sh — the static gates (M-04, PRD §14 T4).
#
# T4 is "terraform fmt -check, terraform validate, tflint"; the Tracker row's
# Acceptance is "static gates pass" and it marks tflint OPTIONAL. Three gates,
# run in that order, each with its own remedy in the failure message.
#
# WHY tflint IS RUN ONCE PER DIRECTORY, with an ABSOLUTE --config: tflint only
# reads `.tflint.hcl` from the directory it runs IN. A single root invocation
# therefore lints the root and silently ignores every module — which is exactly
# the trap CLAUDE.md records from M-13 (dropping `--config` reintroduced the
# warnings the config suppresses). So this walks the root and each `modules/*/`,
# passing the project's config by absolute path each time.
#
# WHY AN UNINITIALISED DIRECTORY IS A FAST FAILURE, not a pass-through:
# `terraform validate` needs providers, so on a fresh clone it fails with its
# own "Please run terraform init" — a message that names neither this repo's
# task nor the fact that the lock is what governs the install. Failing early
# with a pointer at `task install` is more useful than relaying that.
#
# `fmt` is invoked with `-check` and NEVER without: a `validate` task that
# reformatted the tree would be a silent mutation of the operator's files.
#
# Usage: bash scripts/validate.sh
# =============================================================================
set -uo pipefail

_src_dir="${BASH_SOURCE[0]%/*}"
[ "$_src_dir" = "${BASH_SOURCE[0]}" ] && _src_dir="."
# exit 2 is UNTESTED and near-unreachable (it needs `cd ..` to fail from an
# existing script directory). Kept because an unresolvable project dir is a bug
# in this script rather than a dependency problem, and must not be allowed to
# masquerade as either — but not claimed as covered.
PROJECT_DIR="$(cd "$_src_dir/.." && pwd)" || {
  echo "validate: cannot resolve the project directory from '${BASH_SOURCE[0]}'" >&2
  exit 2
}
cd "$PROJECT_DIR" || exit 2

# ---- the IaC binary ---------------------------------------------------------
IAC=""
if command -v terraform >/dev/null 2>&1; then IAC="terraform"
elif command -v tofu >/dev/null 2>&1; then IAC="tofu"
else
  echo "validate: FAILED — neither terraform nor tofu is on PATH." >&2
  echo "  install terraform (https://developer.hashicorp.com/terraform/install)" >&2
  echo "  or tofu (https://opentofu.org/docs/intro/install/), then re-run." >&2
  exit 1
fi
echo "validate: using $IAC ($(command -v "$IAC"))"

# ---- gate 1: formatting -----------------------------------------------------
echo "validate: [1/3] $IAC fmt -check -recursive"
if ! FMT_OUT="$("$IAC" fmt -check -recursive 2>&1)"; then
  [ -n "$FMT_OUT" ] && printf '%s\n' "$FMT_OUT"
  echo "validate: FAILED — the files listed above are not canonically formatted." >&2
  echo "  fix them with: $IAC fmt -recursive" >&2
  echo "  (this task only CHECKS; it will not rewrite your files)" >&2
  exit 1
fi
echo "validate: [1/3] fmt OK"

# ---- gate 2: configuration validity ----------------------------------------
# Guarded on `.terraform/` for the reason in the header. Deliberately NOT
# `.terraform.lock.hcl`: that file is committed (a hard rule), so it exists on
# every fresh clone and proves a provider PIN, not an INIT — the exact dead
# check M-01's review found in scripts/preflight.sh.
if [ ! -d ".terraform" ]; then
  echo "validate: FAILED — providers are not initialised (no .terraform/), so" >&2
  echo "  '$IAC validate' cannot run." >&2
  echo "  run: task install   (providers from the committed lock)" >&2
  echo "  or:  task init      (providers + the configured backend)" >&2
  exit 1
fi
echo "validate: [2/3] $IAC validate"
if ! VAL_OUT="$("$IAC" validate -no-color 2>&1)"; then
  printf '%s\n' "$VAL_OUT"
  echo "validate: FAILED — the configuration is not valid (see above)." >&2
  exit 1
fi
printf '%s\n' "$VAL_OUT"
echo "validate: [2/3] validate OK"

# ---- gate 3: tflint (OPTIONAL per the row) ----------------------------------
if ! command -v tflint >/dev/null 2>&1; then
  echo "validate: [3/3] tflint SKIPPED — not on PATH."
  echo "  The Tracker row marks tflint optional, so this is not a failure."
  echo "  Install it with: GOBIN=~/.local/bin go install github.com/terraform-linters/tflint@latest"
  echo "  (NOT the GitHub release zip — this environment's clock can be behind"
  echo "   the release certificate's notBefore, which fails TLS; see CLAUDE.md)"
  echo "validate: done"
  exit 0
fi

TFLINT_CONFIG="$PROJECT_DIR/.tflint.hcl"

# F13: a missing config is its OWN failure, not a lint finding. Probed: without
# it the run does fail (the safe direction — it does not silently lint with
# default rules), but it reported "tflint: issues in ." above tflint's real
# "Failed to load TFLint config", misattributing a config problem to the code.
if [ ! -f "$TFLINT_CONFIG" ]; then
  echo "validate: FAILED — tflint is installed but $TFLINT_CONFIG is missing." >&2
  echo "  Without it tflint would lint with default rules, which this repo" >&2
  echo "  deliberately overrides (see .tflint.hcl's disabled-rule reasons)." >&2
  echo "  Restore it from git: git checkout -- .tflint.hcl" >&2
  exit 1
fi

# An ARRAY, not a whitespace-joined string consumed by an unquoted `for`: a
# module directory containing a space would otherwise split into two bogus
# paths, and NFR-2 targets Git Bash where such paths are ordinary.
DIRS=(".")
for m in modules/*/; do [ -d "$m" ] && DIRS+=("$m"); done
echo "validate: [3/3] tflint over the root and each module (once per directory)"
TFLINT_FAILED=0
for d in "${DIRS[@]}"; do
  if ! OUT="$( cd "$d" && tflint --config="$TFLINT_CONFIG" --no-color 2>&1 )"; then
    echo "  tflint: issues in $d" >&2
    [ -n "$OUT" ] && printf '%s\n' "$OUT" >&2
    TFLINT_FAILED=1
  elif [ -n "$OUT" ]; then
    # tflint can exit 0 while still printing; surface it rather than hide it.
    echo "  tflint: output from $d"
    printf '%s\n' "$OUT"
  fi
done
if [ "$TFLINT_FAILED" -ne 0 ]; then
  echo "validate: FAILED — tflint reported issues (see above)." >&2
  exit 1
fi
echo "validate: [3/3] tflint OK"

echo "validate: done"
