# =============================================================================
# tests/bastion.tftest.hcl — native mock_provider test for modules/bastion
# (Epic J, PRD §14 T1). No real Azure credentials needed.
#
# J-01 (`count` guard) is proven at the ROOT, not here: the guard lives on the
# module CALL (`count = try(local.bastion.enabled, false) ? 1 : 0`, main.tf) —
# the module has no internal count guard, exactly as modules/egress documents
# for H-01. Root-level coverage is in tests/root_dispatch.tftest.hcl (disabled
# => bastion outputs null; enabled => real). This file covers the module's own
# resources, starting with J-02's public IP.
# =============================================================================

mock_provider "azurerm" {}

run "public_ip_is_standard_static_with_configured_name" {
  # J-02: written BEFORE azurerm_public_ip.this exists — expected red first.
  # Standard/Static is a hard Azure requirement for Bastion (Basic/Dynamic is
  # rejected at create time), so both are asserted, not just the name.
  command = plan

  module {
    source = "./modules/bastion"
  }

  variables {
    resource_group_name = "opencp-dev-control-plane-opencp"
    location            = "westus2"
    public_ip_name      = "opencp-dev-bastion-pip"
  }

  assert {
    condition     = azurerm_public_ip.this.name == "opencp-dev-bastion-pip"
    error_message = "public IP name must equal var.public_ip_name (from bastion.publicIp)"
  }

  assert {
    condition     = azurerm_public_ip.this.allocation_method == "Static"
    error_message = "Bastion requires a Static public IP — Dynamic is rejected by Azure at create time"
  }

  assert {
    condition     = azurerm_public_ip.this.sku == "Standard"
    error_message = "Bastion requires a Standard-SKU public IP — Basic is rejected by Azure at create time"
  }

  assert {
    condition     = azurerm_public_ip.this.resource_group_name == "opencp-dev-control-plane-opencp" && azurerm_public_ip.this.location == "westus2"
    error_message = "public IP must be placed in the configured resource group and location"
  }
}

run "public_ip_name_reads_var_not_hardcoded" {
  # R-01 lesson: the run above uses the same name every other fixture in this
  # repo uses, so on its own it cannot distinguish "reads var.public_ip_name"
  # from "hardcoded to the conventional name". This run supplies a deliberately
  # different, non-default value to prove the wiring is real.
  command = plan

  module {
    source = "./modules/bastion"
  }

  variables {
    resource_group_name = "opencp-alt-rg"
    location            = "eastus2"
    public_ip_name      = "opencp-j02-distinct-pip"
  }

  assert {
    condition     = azurerm_public_ip.this.name == "opencp-j02-distinct-pip"
    error_message = "public IP name must reflect a non-default var.public_ip_name, not always emit the conventional name"
  }

  assert {
    condition     = azurerm_public_ip.this.resource_group_name == "opencp-alt-rg" && azurerm_public_ip.this.location == "eastus2"
    error_message = "resource group / location must reflect non-default vars, not be hardcoded"
  }
}
