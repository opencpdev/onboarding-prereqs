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
