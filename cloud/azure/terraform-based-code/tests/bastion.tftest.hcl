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
    bastion_name        = "opencp-dev-bastion"
    bastion_subnet_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/AzureBastionSubnet"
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
    bastion_name        = "opencp-j02-distinct-bastion"
    bastion_subnet_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-alt-rg/providers/Microsoft.Network/virtualNetworks/opencp-alt-vnet/subnets/AzureBastionSubnet"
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

run "bastion_host_carries_sku_tunneling_and_azurebastionsubnet" {
  # J-03: written BEFORE azurerm_bastion_host.this exists — expected red first.
  # R-3 verified against the pinned azurerm 4.81.0 schema (isolated scratch-dir
  # probe): `sku`, `tunneling_enabled`, and `ip_configuration { name (req),
  # subnet_id (req), public_ip_address_id (opt) }` all match PRD §8.5 exactly —
  # no drift, no azapi fallback needed.
  #
  # sku and tunneling_enabled are real config PASSTHROUGHS, not hardcodes
  # (I-03 test): inputs/schema.cue declares both `sku?` and `enableTunneling?`,
  # and neither needs a value transform. Contrast J-02's Static/Standard PIP,
  # which genuinely has no config field and no valid alternative.
  #
  # Uses apply + override_resource because ip_configuration.public_ip_address_id
  # references azurerm_public_ip.this.id, a computed attribute unknown at plan
  # time even under mock_provider (same H-03/I-12 chained-id situation), and the
  # assertion below checks it for exact equality rather than merely non-null.
  command = apply

  override_resource {
    target = azurerm_public_ip.this
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/publicIPAddresses/opencp-dev-bastion-pip"
    }
  }

  module {
    source = "./modules/bastion"
  }

  variables {
    resource_group_name = "opencp-dev-control-plane-opencp"
    location            = "westus2"
    public_ip_name      = "opencp-dev-bastion-pip"
    bastion_name        = "opencp-dev-bastion"
    sku                 = "Standard"
    tunneling_enabled   = true
    bastion_subnet_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/AzureBastionSubnet"
  }

  assert {
    condition     = azurerm_bastion_host.this.name == "opencp-dev-bastion" && azurerm_bastion_host.this.resource_group_name == "opencp-dev-control-plane-opencp" && azurerm_bastion_host.this.location == "westus2"
    error_message = "bastion host name/resource group/location must come from their config-driven variables"
  }

  assert {
    condition     = azurerm_bastion_host.this.sku == "Standard"
    error_message = "bastion sku must equal var.sku (bastion.sku) — Standard or Premium is required for tunneling"
  }

  assert {
    condition     = azurerm_bastion_host.this.tunneling_enabled == true
    error_message = "tunneling_enabled must equal var.tunneling_enabled (bastion.enableTunneling) — required for the node-SSH-over-Bastion path (DL-7)"
  }

  assert {
    condition     = azurerm_bastion_host.this.ip_configuration[0].subnet_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/AzureBastionSubnet" && azurerm_bastion_host.this.ip_configuration[0].name == "configuration"
    error_message = "ip_configuration must be the reserved AzureBastionSubnet (PRD §8.5, Azure rejects any other subnet name) with the fixed ip_configuration name"
  }

  assert {
    condition     = azurerm_bastion_host.this.ip_configuration[0].public_ip_address_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/publicIPAddresses/opencp-dev-bastion-pip"
    error_message = "ip_configuration.public_ip_address_id must reference THIS module's own public IP (J-02), not an unrelated id"
  }
}

run "bastion_sku_and_tunneling_read_var_not_hardcoded" {
  # J-03, R-01 lesson: the run above uses PRD's own stated values (Standard,
  # true), so on its own it cannot distinguish "reads the config" from
  # "hardcoded to PRD's values". This run supplies the other legal SKU and
  # tunneling=false to prove both are genuinely wired.
  command = plan

  module {
    source = "./modules/bastion"
  }

  variables {
    resource_group_name = "opencp-alt-rg"
    location            = "eastus2"
    public_ip_name      = "opencp-j03-distinct-pip"
    bastion_name        = "opencp-j03-distinct-bastion"
    sku                 = "Premium"
    tunneling_enabled   = false
    bastion_subnet_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-alt-rg/providers/Microsoft.Network/virtualNetworks/opencp-alt-vnet/subnets/AzureBastionSubnet"
  }

  assert {
    condition     = azurerm_bastion_host.this.sku == "Premium"
    error_message = "sku must reflect a non-default var.sku, not always emit \"Standard\""
  }

  assert {
    condition     = azurerm_bastion_host.this.tunneling_enabled == false
    error_message = "tunneling_enabled must reflect a false var.tunneling_enabled, not always emit true"
  }

  assert {
    condition     = azurerm_bastion_host.this.name == "opencp-j03-distinct-bastion" && azurerm_bastion_host.this.ip_configuration[0].subnet_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-alt-rg/providers/Microsoft.Network/virtualNetworks/opencp-alt-vnet/subnets/AzureBastionSubnet"
    error_message = "bastion name and subnet_id must reflect non-default values, not be hardcoded"
  }
}

run "full_acceptance_sku_tunneling_and_subnet" {
  # J-05: the Tracker row's Acceptance names three features together — "SKU +
  # tunneling + subnet". Every run above asserts these individually or in the
  # J-03 pair; none proves all three hold SIMULTANEOUSLY on one host alongside
  # the J-02 public IP it depends on. Same consolidation shape as I-13, and the
  # same honest framing: all three are already implemented (J-02/J-03), so this
  # run is green on first execution — its value is as a regression guard
  # against cross-feature breakage, and mutation testing (not a red phase) is
  # its correctness proof.
  #
  # Uses NON-DEFAULT values throughout (Premium / tunneling irrelevant to the
  # default / distinct names and subnet) so the run is falsifiable against
  # hardcoding as well as swapping — the R-01 lesson, applied per-attribute the
  # way I-13 had to be corrected to do.
  command = apply

  module {
    source = "./modules/bastion"
  }

  variables {
    resource_group_name = "opencp-j05-rg"
    location            = "centralus"
    public_ip_name      = "opencp-j05-pip"
    bastion_name        = "opencp-j05-bastion"
    sku                 = "Premium"
    tunneling_enabled   = true
    bastion_subnet_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-j05-rg/providers/Microsoft.Network/virtualNetworks/opencp-j05-vnet/subnets/AzureBastionSubnet"
  }

  # SKU (J-03)
  assert {
    condition     = azurerm_bastion_host.this.sku == "Premium"
    error_message = "full-acceptance: sku must reflect the configured value (SKU)"
  }

  # tunneling (J-03, DL-7)
  assert {
    condition     = azurerm_bastion_host.this.tunneling_enabled == true
    error_message = "full-acceptance: tunneling_enabled must be true (tunneling)"
  }

  # subnet (J-03) — reserved AzureBastionSubnet, and the host's IP config must
  # point at THIS module's own public IP, not some other address.
  assert {
    condition     = azurerm_bastion_host.this.ip_configuration[0].subnet_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-j05-rg/providers/Microsoft.Network/virtualNetworks/opencp-j05-vnet/subnets/AzureBastionSubnet"
    error_message = "full-acceptance: ip_configuration must sit in the reserved AzureBastionSubnet (subnet)"
  }

  assert {
    condition     = azurerm_bastion_host.this.ip_configuration[0].public_ip_address_id == azurerm_public_ip.this.id
    error_message = "full-acceptance: ip_configuration must reference this module's own public IP"
  }

  # the J-02 public IP the host depends on must still be Standard/Static — a
  # Basic or Dynamic address is rejected by Azure for a Bastion host, so this
  # is part of the same acceptance, not a separate concern.
  assert {
    condition     = azurerm_public_ip.this.sku == "Standard" && azurerm_public_ip.this.allocation_method == "Static" && azurerm_public_ip.this.name == "opencp-j05-pip"
    error_message = "full-acceptance: the bastion public IP must remain Standard/Static with the configured name"
  }

  # host identity fields still track config in the same plan
  assert {
    condition     = azurerm_bastion_host.this.name == "opencp-j05-bastion" && azurerm_bastion_host.this.resource_group_name == "opencp-j05-rg" && azurerm_bastion_host.this.location == "centralus"
    error_message = "full-acceptance: host name/resource group/location must track config alongside the other three features"
  }
}

run "tunneling_defaults_on_when_variable_omitted" {
  # J-03, review round-2 finding 2 (module half): the root fixture proves the
  # main.tf fallback; this proves modules/bastion's own variable default. Both
  # were independently mutable from true to false with the suite staying green.
  command = plan

  module {
    source = "./modules/bastion"
  }

  variables {
    resource_group_name = "opencp-dev-control-plane-opencp"
    location            = "westus2"
    public_ip_name      = "opencp-dev-bastion-pip"
    bastion_name        = "opencp-dev-bastion"
    bastion_subnet_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/AzureBastionSubnet"
    # sku and tunneling_enabled deliberately OMITTED — relying on the defaults.
  }

  assert {
    condition     = azurerm_bastion_host.this.tunneling_enabled == true && azurerm_bastion_host.this.sku == "Standard"
    error_message = "omitting the sku/tunneling_enabled variables must fall back to Standard + tunneling ON, not to a non-tunneling bastion"
  }
}
