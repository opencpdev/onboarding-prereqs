# =============================================================================
# providers.tf — provider configuration.
#
# Subscription wiring (PRD §16): config.subscriptionId reaches azurerm via the
# ARM_SUBSCRIPTION_ID env var, exported by the `preflight` task from
# input.yaml — not hard-coded here. az CLI auth (`az login`) is the default
# credential path; ARM_* env vars override it for CI/service-principal runs.
# =============================================================================
provider "azurerm" {
  features {}
}

provider "azuread" {}

# Escape hatch for preview/GA-gap resources azurerm doesn't cover yet (DL-T4).
provider "azapi" {}
