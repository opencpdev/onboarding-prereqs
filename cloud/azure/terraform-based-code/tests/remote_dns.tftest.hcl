# =============================================================================
# tests/remote_dns.tftest.hcl — native mock_provider test for modules/remote_dns
# (Epic L, PRD §8.7, DL-9). No real Azure credentials needed.
#
# L-01 is a `count`-guard row and ships no standalone code, following the
# H-01/J-01/K-01 precedent: the guard is `count` on the module CALL in root
# main.tf, not inside the module, so "disabled => no resources" is a ROOT
# property. It is asserted by two runs in tests/root_dispatch.tftest.hcl —
# `all_levels_disabled_produces_null_outputs_everywhere` and
# `remote_dns_disabled_while_five_other_levels_are_on` — not here, because a
# module-level test cannot see a guard that lives on its own call site. The
# second run exists because the first alone could not tell which key the guard
# reads.
#
# NOT L-05. L-05's Acceptance is "resources only when enabled"; this file was
# created here because L-02 needed a red test to drive, and it must not be used
# to close L-05 on its own — the guard it would have to exercise lives at the
# module's CALL SITE, which this file cannot reach.
#
# Fixture-distinctness (R-01): every value below is deliberately DIFFERENT from
# the ones tests/data/dnsresolver-enabled.yaml carries (that fixture uses
# `opencp-dev-dnsres-rg` / `eastus2` / `opencp-dev-dnsres-resolver` — the last of
# those was itself made distinct from the conventional `opencp-dev-dnsresolver`
# after review measured that a root hardcode to the conventional string survived
# the entire suite). Hardcoding an
# attribute to either set therefore fails the other test. Values distinct on the
# axis under test from EVERY fixture reaching the same code path is the standard;
# "distinct from valid.yaml" is not enough.
# =============================================================================

mock_provider "azurerm" {}

run "resolver_is_named_placed_and_linked_to_the_vnet" {
  # L-02: written BEFORE modules/remote_dns has any resource — expected red.
  # R-3 schema probe against azurerm 4.81.0 — mandatory: first use of the
  # `azurerm_private_dns_resolver*` resource family in this track (only the
  # resolver itself exists at this commit; the inbound endpoint arrives at
  # L-03). NO drift from PRD §8.7. Verified attribute
  # names on `azurerm_private_dns_resolver` are name / location /
  # resource_group_name / virtual_network_id, all four REQUIRED. The PRD's
  # "linked to the vnet" is expressed as `virtual_network_id`, not a nested
  # block, so no azapi fallback is needed.
  command = plan

  module {
    source = "./modules/remote_dns"
  }

  variables {
    resource_group_name = "opencp-dev-l02-rg"
    location            = "northeurope"
    resolver_name       = "opencp-dev-l02-resolver"
    vnet_id             = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-l02-rg/providers/Microsoft.Network/virtualNetworks/opencp-dev-l02-vnet"
  }

  assert {
    condition     = azurerm_private_dns_resolver.this.name == "opencp-dev-l02-resolver"
    error_message = "resolver name must come from var.resolver_name (dnsResolver.name), not a hardcoded or conventional value"
  }

  assert {
    condition     = azurerm_private_dns_resolver.this.resource_group_name == "opencp-dev-l02-rg"
    error_message = "resolver resource_group_name must come from var.resource_group_name (config.resourceGroup)"
  }

  assert {
    condition     = azurerm_private_dns_resolver.this.location == "northeurope"
    error_message = "resolver location must come from var.location (config.location)"
  }

  assert {
    condition     = azurerm_private_dns_resolver.this.virtual_network_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-l02-rg/providers/Microsoft.Network/virtualNetworks/opencp-dev-l02-vnet"
    error_message = "resolver must be linked to the VNet id passed in var.vnet_id (PRD §8.7 \"linked to the vnet\"), not to a different or null id"
  }
}
