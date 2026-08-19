# =============================================================================
# tests/network.tftest.hcl — native mock_provider test for modules/network
# (F-05, PRD §14 T1, DL-15). Tests the module directly (not the root config),
# with `mock_provider "azurerm"` fully faking the provider — no real Azure
# credentials needed, no backend involved at all. This is the correct
# mechanism for module-level TDD going forward; retro-fitted onto F-01 after
# the operator flagged it wasn't used the first time.
# =============================================================================

mock_provider "azurerm" {}

run "resource_group_has_correct_name_and_location" {
  command = plan

  module {
    source = "./modules/network"
  }

  variables {
    resource_group_name  = "opencp-dev-control-plane-opencp"
    location              = "westus2"
    vnet_name             = "opencp-dev-vnet"
    vnet_address_prefixes = ["10.68.18.0/24", "10.68.19.0/24"]
  }

  assert {
    condition     = azurerm_resource_group.this.name == "opencp-dev-control-plane-opencp"
    error_message = "azurerm_resource_group.this.name must equal var.resource_group_name"
  }

  assert {
    condition     = azurerm_resource_group.this.location == "westus2"
    error_message = "azurerm_resource_group.this.location must equal var.location"
  }
}

run "vnet_has_both_address_prefixes" {
  # F-02, DL-3: written BEFORE the VNet resource/variables exist — expected
  # to fail red first (undeclared variable / undeclared resource).
  command = plan

  module {
    source = "./modules/network"
  }

  variables {
    resource_group_name  = "opencp-dev-control-plane-opencp"
    location              = "westus2"
    vnet_name             = "opencp-dev-vnet"
    vnet_address_prefixes = ["10.68.18.0/24", "10.68.19.0/24"]
  }

  assert {
    condition     = contains(azurerm_virtual_network.this.address_space, "10.68.18.0/24")
    error_message = "azurerm_virtual_network.this.address_space must contain 10.68.18.0/24"
  }

  assert {
    condition     = contains(azurerm_virtual_network.this.address_space, "10.68.19.0/24")
    error_message = "azurerm_virtual_network.this.address_space must contain 10.68.19.0/24"
  }

  assert {
    condition     = length(azurerm_virtual_network.this.address_space) == 2
    error_message = "azurerm_virtual_network.this.address_space must have exactly 2 prefixes (DL-3)"
  }
}
