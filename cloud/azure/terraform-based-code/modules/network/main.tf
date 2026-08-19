# =============================================================================
# modules/network/main.tf — network level (PRD §8.1). F-01: resource group
# only; VNet (F-02) and subnets (F-03) land next.
# =============================================================================

resource "azurerm_resource_group" "this" {
  name     = var.resource_group_name
  location = var.location
}
