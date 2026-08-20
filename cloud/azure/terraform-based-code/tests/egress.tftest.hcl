# =============================================================================
# tests/egress.tftest.hcl — native mock_provider test for modules/egress
# (H-06, PRD §14 T1, DL-15). No real Azure credentials needed.
# =============================================================================

mock_provider "azurerm" {}

run "firewall_public_ip_is_standard_static" {
  # H-02: written BEFORE the resource/variables exist — expected red first.
  command = plan

  module {
    source = "./modules/egress"
  }

  variables {
    resource_group_name    = "opencp-dev-control-plane-opencp"
    location                = "westus2"
    firewall_public_ip_name = "opencp-dev-fw-pip"
    firewall_name            = "opencp-dev-fw"
    firewall_subnet_id       = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/AzureFirewallSubnet"
    route_table_name         = "opencp-dev-rt-egress"
  }

  assert {
    condition     = azurerm_public_ip.firewall.name == "opencp-dev-fw-pip"
    error_message = "firewall PIP name must equal var.firewall_public_ip_name"
  }

  assert {
    condition     = azurerm_public_ip.firewall.allocation_method == "Static"
    error_message = "firewall PIP must be Static (required for Standard SKU)"
  }

  assert {
    condition     = azurerm_public_ip.firewall.sku == "Standard"
    error_message = "firewall PIP must be Standard SKU (required for Azure Firewall)"
  }
}

run "firewall_in_azurefirewallsubnet_with_private_ip" {
  # H-03: written BEFORE azurerm_firewall/its variables exist — expected red
  # first. Uses apply since ip_configuration's private_ip_address is
  # computed (learned in F-04/G-03/G-04).
  command = apply

  # mock_provider's default random-string mock for a computed id isn't a
  # valid Azure resource-id shape, and azurerm_firewall's own client-side ID
  # parsing rejects it even under full mocking — override it with a
  # realistic-looking PublicIPAddress id so the dependent firewall resource
  # can actually be planned/applied.
  override_resource {
    target = azurerm_public_ip.firewall
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/publicIPAddresses/opencp-dev-fw-pip"
    }
  }

  module {
    source = "./modules/egress"
  }

  variables {
    resource_group_name    = "opencp-dev-control-plane-opencp"
    location                = "westus2"
    firewall_public_ip_name = "opencp-dev-fw-pip"
    firewall_name            = "opencp-dev-fw"
    firewall_subnet_id       = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/AzureFirewallSubnet"
    route_table_name         = "opencp-dev-rt-egress"
  }

  assert {
    condition     = azurerm_firewall.this.name == "opencp-dev-fw"
    error_message = "firewall name must equal var.firewall_name"
  }

  assert {
    condition     = azurerm_firewall.this.ip_configuration[0].subnet_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/AzureFirewallSubnet"
    error_message = "firewall must be placed in AzureFirewallSubnet"
  }

  assert {
    condition     = azurerm_firewall.this.ip_configuration[0].public_ip_address_id == azurerm_public_ip.firewall.id
    error_message = "firewall must use the firewall public IP"
  }

  assert {
    condition     = output.firewall_private_ip == azurerm_firewall.this.ip_configuration[0].private_ip_address
    error_message = "firewall_private_ip output must reference the real firewall private IP"
  }
}

run "default_route_points_to_firewall_private_ip" {
  # H-04: written BEFORE azurerm_route_table/azurerm_route exist — expected
  # red first. Uses apply for the same computed-attribute reason as above.
  command = apply

  override_resource {
    target = azurerm_public_ip.firewall
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/publicIPAddresses/opencp-dev-fw-pip"
    }
  }

  module {
    source = "./modules/egress"
  }

  variables {
    resource_group_name    = "opencp-dev-control-plane-opencp"
    location                = "westus2"
    firewall_public_ip_name = "opencp-dev-fw-pip"
    firewall_name            = "opencp-dev-fw"
    firewall_subnet_id       = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/AzureFirewallSubnet"
    route_table_name         = "opencp-dev-rt-egress"
  }

  assert {
    condition     = azurerm_route_table.this.name == "opencp-dev-rt-egress"
    error_message = "route table name must equal var.route_table_name"
  }

  assert {
    condition     = azurerm_route.default.address_prefix == "0.0.0.0/0"
    error_message = "default route must cover 0.0.0.0/0"
  }

  assert {
    condition     = azurerm_route.default.next_hop_type == "VirtualAppliance"
    error_message = "default route must use next_hop_type = VirtualAppliance"
  }

  assert {
    condition     = azurerm_route.default.next_hop_in_ip_address == azurerm_firewall.this.ip_configuration[0].private_ip_address
    error_message = "default route's next hop must be the firewall's private IP"
  }
}
