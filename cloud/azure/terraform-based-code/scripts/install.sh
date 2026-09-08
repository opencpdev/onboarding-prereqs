#!/usr/bin/env bash
# =============================================================================
# scripts/install.sh — reproducible dependency install (M-02, PRD §13).
#
# PRD §13 lists `install` as "providers + Go deps for terratest"; the Tracker
# row's Acceptance is the single word "reproducible install". This is what that
# is taken to mean, stated because the row does not:
#
#   Providers are resolved from the COMMITTED `.terraform.lock.hcl` and that
#   file is NOT rewritten. `versions.tf` pins with `~>` RANGES (`~> 4.0` etc.),
#   so the lock — not `versions.tf` — is what makes two installs identical.
#   The mechanism is `init -lockfile=readonly`, which FAILS rather than
#   silently re-resolving a range to a newer patch.
#
#   What readonly does NOT do is avoid the network: measured, terraform still
#   FETCHES an uncovered provider (646 MB of downloads, ~8s) and refuses only
#   afterwards. An earlier version of this header and of the tests claimed it
#   "refuses without any network fetch" — false. The property that actually
#   holds is about the OUTCOME, not the I/O: whether or not the fetch succeeds,
#   the lock is never written and the command fails.
#
# Two deliberate choices:
#   - `-backend=false`: `install` must not need backend config or Azure
#     credentials. Configuring the backend is `task init`'s job (M-03/C-03).
#   - the missing-lock case is checked EXPLICITLY before any network call,
#     rather than left to terraform. It gives a message that names the reason,
#     and it makes the refusal deterministic and instant instead of dependent
#     on registry behaviour.
#
# The lock is compared with `$(<file)` rather than `sha256sum`/`cmp` so this
# script keeps working on a minimal PATH — the same discipline
# scripts/preflight.sh is built on, and what lets the branch tests run against
# a stub PATH.
#
# Go deps are OPTIONAL by design: PRD §16 says the Go toolchain is needed "only
# if running Terratest", and `tests/terratest/` holds no `.go` files or `go.mod`
# until M-05/T3 introduces them. So a missing `go.mod` SKIPS (loudly), while a
# `go.mod` that IS present makes the Go toolchain required.
#
# Usage: bash scripts/install.sh
# =============================================================================
set -uo pipefail

_src_dir="${BASH_SOURCE[0]%/*}"
[ "$_src_dir" = "${BASH_SOURCE[0]}" ] && _src_dir="."
PROJECT_DIR="$(cd "$_src_dir/.." && pwd)" || {
  echo "install: cannot resolve the project directory from '${BASH_SOURCE[0]}'" >&2
  exit 2
}
cd "$PROJECT_DIR" || exit 2

LOCK=".terraform.lock.hcl"
TERRATEST_DIR="tests/terratest"

# ---- 1. the IaC binary ------------------------------------------------------
IAC=""
if command -v terraform >/dev/null 2>&1; then IAC="terraform"
elif command -v tofu >/dev/null 2>&1; then IAC="tofu"
else
  echo "install: FAILED — neither terraform nor tofu is on PATH." >&2
  echo "  install terraform (https://developer.hashicorp.com/terraform/install)" >&2
  echo "  or tofu (https://opentofu.org/docs/intro/install/), then re-run." >&2
  exit 1
fi
echo "install: using $IAC ($(command -v "$IAC"))"

# ---- 2. the committed lock is the precondition for reproducibility ---------
if [ ! -f "$LOCK" ]; then
  echo "install: FAILED — $LOCK is missing, and this task refuses to create one." >&2
  echo "  A reproducible install resolves providers from the COMMITTED lock." >&2
  echo "  Without it, terraform would re-resolve versions.tf's '~>' ranges and" >&2
  echo "  could pick different provider patches than the tree was tested with." >&2
  echo "  Restore it from git (git checkout -- $LOCK); regenerate it only" >&2
  echo "  deliberately, with '$IAC init -upgrade', and commit the result." >&2
  exit 1
fi
LOCK_BEFORE="$(<"$LOCK")"

# ---- 3. providers ----------------------------------------------------------
echo "install: resolving providers from $LOCK (-lockfile=readonly)"
# Output is captured and re-printed so the failure branch can INSPECT it. The
# first version printed unconditional advice to run `$IAC init -upgrade` for any
# init failure at all — and that advice was emitted verbatim on a BACKEND error
# and on a disk-full error, both observed. `init -upgrade` REWRITES the lock,
# i.e. the single thing this script exists to prevent, so telling an operator to
# run it after an unrelated failure is actively dangerous. Now the advice is
# gated on the failure actually being about lock coverage.
INIT_OUT="$("$IAC" init -backend=false -input=false -lockfile=readonly -no-color 2>&1)"
INIT_RC=$?
printf '%s\n' "$INIT_OUT"
if [ "$INIT_RC" -ne 0 ]; then
  echo "install: FAILED — provider install did not complete." >&2
  case "$INIT_OUT" in
    *"Provider dependency changes detected"*|*"lock file"*|*"dependency lock"*)
      echo "  $LOCK does not cover what versions.tf requires. If you changed a" >&2
      echo "  provider constraint deliberately, run '$IAC init -upgrade' and" >&2
      echo "  commit the updated lock." >&2
      ;;
    *)
      # The dangerous command is deliberately NOT NAMED in this branch. Naming
      # it even to forbid it ("Do NOT run '... init -upgrade'") made the safety
      # property untestable: any grep for the command matches the prohibition
      # too, so a mutation that turned the prohibition into advice stayed green.
      # Now the string appears only where it is genuinely the right remedy, and
      # its absence here is a meaningful assertion.
      echo "  This is NOT a lock-coverage failure — fix the error above and" >&2
      echo "  re-run. Do not try to refresh or regenerate $LOCK for it: this" >&2
      echo "  task exists to keep that file stable." >&2
      ;;
  esac
  exit 1
fi

# ---- 4. belt-and-braces: the lock must not have been rewritten -------------
# UNPROVEN BY CONSTRUCTION, and labelled as such rather than as coverage: while
# `-lockfile=readonly` is in place terraform cannot write the lock, so this can
# never fire and no test can make it fire. It exists to catch the flag being
# removed or renamed by a future edit. An earlier comment here called it "(the
# Acceptance)", which overstated a branch that is deliberately dead.
if [ "$(<"$LOCK")" != "$LOCK_BEFORE" ]; then
  echo "install: FAILED — $LOCK changed during install, so this was NOT reproducible." >&2
  echo "  -lockfile=readonly should have prevented this; treat it as a bug." >&2
  exit 1
fi
echo "install: providers OK — $LOCK unchanged"

# ---- 5. Go deps for Terratest (optional) -----------------------------------
if [ -f "$TERRATEST_DIR/go.mod" ]; then
  if ! command -v go >/dev/null 2>&1; then
    echo "install: FAILED — $TERRATEST_DIR/go.mod exists but the Go toolchain is not on PATH." >&2
    echo "  Terratest needs Go (PRD §16: required only when running Terratest)." >&2
    echo "  install Go (https://go.dev/dl/) then re-run, or remove the go.mod." >&2
    exit 1
  fi
  echo "install: go mod download in $TERRATEST_DIR"
  if ! ( cd "$TERRATEST_DIR" && go mod download ); then
    echo "install: FAILED — go mod download failed in $TERRATEST_DIR." >&2
    exit 1
  fi
  echo "install: Go deps OK"
else
  echo "install: Go deps SKIPPED — no $TERRATEST_DIR/go.mod yet."
  echo "  The Terratest layer (PRD §14 T3) arrives with M-05's test:integration"
  echo "  task; this step starts working the moment a go.mod lands there."
fi

echo "install: done"
