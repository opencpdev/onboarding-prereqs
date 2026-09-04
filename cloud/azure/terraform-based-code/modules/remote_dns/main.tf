# =============================================================================
# modules/remote_dns/main.tf — Azure Private DNS Resolver (PRD §8.7, DL-9).
#
# Purpose (DL-9): the AKS cluster uses Azure's SYSTEM-managed private DNS zone
# (DL-2), which off-VNet clients cannot resolve. This level exists only so such
# clients can resolve that zone. PRD §8.1 (PRD.md:163) and §8.7 (PRD.md:212) both say the `...-resolver-
# outbound` subnet is "reserved/delegated but NOT provisioned". This repo
# deviates from that note, pre-existing and not introduced by L-03:
# `inputs/input.example.yaml` and the fixtures declare it under
# `network.subnets`, and modules/network creates one subnet per entry — so
# the subnet DOES exist and is in the network module's map. That deviation
# is what makes its id a legal, same-typed WRONG value for the DL-9
# mutations, and what lets this run override that address. What PRD
# certainly means, and what this level honours, is that no outbound ENDPOINT
# and no forwarding ruleset are built.
#
# L-01 (`count` guard): there is no guard in this file and no `enabled`
# variable. The guard is `count = try(local.dns_resolver.enabled, false) ? 1 : 0`
# on the module CALL in root main.tf — the same decision taken for H-01/egress,
# J-01/bastion and K-01/access, so all seven levels dispatch identically. The
# consequence is that "disabled => no resources" cannot be tested from inside
# this module; it is a ROOT property. The LIVE proof is
# run "disabled_dns_resolver_creates_no_resources" in tests/remote_dns_disabled.tftest.hcl
# (L-05), which asserts `length(module.remote_dns) == 0` and fires in the real
# suite. tests/root_dispatch.tftest.hcl carries the related dispatch runs,
# including `remote_dns_disabled_while_five_other_levels_are_on`, which exists
# because review measured that an all-levels-off run ALONE cannot tell WHICH key
# the guard reads — a guard rewritten to `try(local.bastion.enabled, false)`
# passed the entire suite. No run count is quoted: it was "TWO" in four places
# and went stale the moment L-05 added another.
#
# Provider-schema verification (R-3, mandatory here because this is the first
# use of `azurerm_private_dns_resolver*` in this track): probed azurerm 4.81.0
# with `terraform providers schema -json`. NO drift from PRD §8.7 — the resolver
# takes name / location / resource_group_name / virtual_network_id, all four
# REQUIRED, and the inbound endpoint's `ip_configurations` really is that plural
# name (a list block, min 1, max 1). PRD §8 mappings are only "intended", and
# this track has found real drift before (I-04's
# `virtual_network_integration_enabled`, I-10's `automatic_upgrade_channel`), so
# the probe is not skippable on precedent.
# =============================================================================

resource "azurerm_private_dns_resolver" "this" {
  name                = var.resolver_name
  resource_group_name = var.resource_group_name
  location            = var.location
  virtual_network_id  = var.vnet_id
}

# L-03: the inbound endpoint (PRD §8.7, DL-9) — the only endpoint this level
# builds. `ip_configurations` really is that plural name and is a LIST block with
# min_items = 1 / max_items = 1, verified by L-02's schema probe of azurerm
# 4.81.0 rather than assumed from PRD prose. `private_ip_address` is
# Optional+COMPUTED there, so it is not set here (Azure allocates it) and L-04's
# inbound-IP output will be unknown at plan.
resource "azurerm_private_dns_resolver_inbound_endpoint" "this" {
  name                    = var.inbound_endpoint_name
  location                = var.location
  private_dns_resolver_id = azurerm_private_dns_resolver.this.id

  ip_configurations {
    subnet_id = var.inbound_subnet_id
  }
}
