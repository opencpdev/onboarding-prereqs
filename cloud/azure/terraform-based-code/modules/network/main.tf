# =============================================================================
# modules/network/main.tf — network level (PRD §8.1). F-01: resource group
# only; VNet (F-02) and subnets (F-03) land next.
# =============================================================================

resource "azurerm_resource_group" "this" {
  name     = var.resource_group_name
  location = var.location
}

# F-02, DL-3: multi-prefix address space (original /24 was full, second
# prefix added for the API-server delegated + management subnets).
resource "azurerm_virtual_network" "this" {
  name                = var.vnet_name
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  address_space       = var.vnet_address_prefixes
}

# F-03, DL-5: separate azurerm_subnet resources (never inline subnet {}
# blocks on the VNet — the known ARM/Terraform inline-vs-child conflict).
# delegation {} only appears when the subnet actually needs one.
resource "azurerm_subnet" "this" {
  for_each = { for s in var.subnets : s.name => s }

  name                 = each.value.name
  resource_group_name  = azurerm_resource_group.this.name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = [each.value.address_prefix]

  dynamic "delegation" {
    for_each = each.value.delegation != null ? [each.value.delegation] : []
    content {
      name = "delegation"
      service_delegation {
        name = delegation.value
      }
    }
  }
}
