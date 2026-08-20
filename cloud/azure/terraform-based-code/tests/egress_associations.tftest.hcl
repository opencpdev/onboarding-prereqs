# =============================================================================
# tests/egress_associations.tftest.hcl — H-05's mock_provider test, split into
# its own file. Discovered empirically: the identical run block passes cleanly
# alone, but fails when it's the 4th run appended after 3 others in the same
# file (a cross-run mock_provider/override_resource interference — the earlier
# runs also create azurerm_route_table.this at the same address, and something
# in the shared provider state across runs makes the override stop taking
# effect for a resource address touched by a prior run). Splitting the file is
# the reliable fix, proven by testing the exact same content standalone.
# =============================================================================

mock_provider "azurerm" {}

run "node_subnets_associated_with_egress_route_table" {
  # H-05: written BEFORE azurerm_subnet_route_table_association/its variable
  # exist — expected red first.
  command = apply

  override_resource {
    target = azurerm_public_ip.firewall
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/publicIPAddresses/opencp-dev-fw-pip"
    }
  }

  override_resource {
    target = azurerm_route_table.this
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/routeTables/opencp-dev-rt-egress"
    }
  }

  module {
    source = "./modules/egress"
  }

  variables {
    resource_group_name     = "opencp-dev-control-plane-opencp"
    location                = "westus2"
    firewall_public_ip_name = "opencp-dev-fw-pip"
    firewall_name           = "opencp-dev-fw"
    firewall_subnet_id      = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/AzureFirewallSubnet"
    route_table_name        = "opencp-dev-rt-egress"
    associate_subnet_ids = {
      "opencp-dev-aks-nodepool1" = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool1"
      "opencp-dev-aks-nodepool2" = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool2"
    }
  }

  assert {
    condition     = length(keys(azurerm_subnet_route_table_association.this)) == 2
    error_message = "both configured subnets must be associated"
  }

  assert {
    condition     = azurerm_subnet_route_table_association.this["opencp-dev-aks-nodepool1"].subnet_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool1"
    error_message = "association subnet_id must match the configured subnet"
  }

  assert {
    condition     = azurerm_subnet_route_table_association.this["opencp-dev-aks-nodepool1"].route_table_id == azurerm_route_table.this.id
    error_message = "association must reference the egress route table"
  }
}
