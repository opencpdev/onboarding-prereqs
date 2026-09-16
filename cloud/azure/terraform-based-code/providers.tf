# =============================================================================
# providers.tf — provider configuration.
#
# Subscription wiring (PRD §16): config.subscriptionId reaches azurerm via the
# ARM_SUBSCRIPTION_ID env var, exported by the `preflight` task from
# input.yaml — not hard-coded here. `task preflight` emits
# `export ARM_SUBSCRIPTION_ID=<id>` on stdout — a child process cannot mutate
# its parent's environment, so the operator evals it:
#   eval "$(bash scripts/preflight.sh inputs/input.yaml | grep '^export ARM_')"
# It is deliberately NOT wired as a dependency of any task: `init` reads
# input.yaml with yq directly. (An earlier draft of this very comment said
# "the Taskfile's own `init` does exactly that", which the Taskfile's own
# ARM_SUBSCRIPTION_ID note contradicts — caught by reading the source it
# claimed, in the same change that corrected the stale paragraph below.)
#
# THIS COMMENT WAS STALE UNTIL N-02. It read "That task doesn't exist yet
# (R-08 ... preflight lands with Epic M)" and told the reader to set the
# variable themselves in the meantime — written before M-01, still there long
# after M-01 shipped preflight, and contradicted by N-02's own secrets
# documentation. Corrected here because N-02 is the row that documents the
# credential path, and a provider file describing a task as nonexistent is
# the load-bearing kind of wrong comment.
#
# Credentials (O-1, see README "Secrets and state"): `az login` is the default
# path locally; in CI it is OIDC / workload identity federation, so no
# long-lived secret exists. ARM_* env vars override for service-principal
# runs. Nothing here reads a Key Vault data source, by decision — that would
# persist the secret into state.
# =============================================================================
provider "azurerm" {
  features {}
}

provider "azuread" {}

# Escape hatch for preview/GA-gap resources azurerm doesn't cover yet (DL-T4).
provider "azapi" {}
