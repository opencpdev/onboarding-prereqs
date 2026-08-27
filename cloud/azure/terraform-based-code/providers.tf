# =============================================================================
# providers.tf — provider configuration.
#
# Subscription wiring (PRD §16): config.subscriptionId is INTENDED to reach
# azurerm via the ARM_SUBSCRIPTION_ID env var, exported by a future
# `preflight` task from input.yaml — not hard-coded here. That task doesn't
# exist yet (R-08, Epic-A-I-fixes: Taskfile.yml only has `init` and
# `backend:bootstrap` today, per its own header comment — preflight lands
# with Epic M). Until then, set ARM_SUBSCRIPTION_ID yourself (or rely on
# `az login`'s default subscription) before running any `terraform`/`task`
# command. az CLI auth (`az login`) is the default credential path; ARM_*
# env vars override it for CI/service-principal runs.
# =============================================================================
provider "azurerm" {
  features {}
}

provider "azuread" {}

# Escape hatch for preview/GA-gap resources azurerm doesn't cover yet (DL-T4).
provider "azapi" {}
