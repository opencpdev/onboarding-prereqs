# =============================================================================
# modules/remote_dns/main.tf — Azure Private DNS Resolver (PRD §8.7, DL-9).
#
# Purpose (DL-9): the AKS cluster uses Azure's SYSTEM-managed private DNS zone
# (DL-2), which off-VNet clients cannot resolve. This level exists only so such
# clients can resolve that zone. PRD §8.7 is explicit that ONLY the inbound
# endpoint is built — the reserved `...-resolver-outbound` subnet is
# deliberately NOT provisioned, and the outbound endpoint / forwarding ruleset
# are out of scope.
#
# L-01 (`count` guard): there is no guard in this file and no `enabled`
# variable. The guard is `count = try(local.dns_resolver.enabled, false) ? 1 : 0`
# on the module CALL in root main.tf — the same decision taken for H-01/egress,
# J-01/bastion and K-01/access, so all seven levels dispatch identically. The
# consequence is that "disabled => no resources" cannot be tested from inside
# this module; it is a ROOT property, asserted by TWO runs in
# tests/root_dispatch.tftest.hcl: `all_levels_disabled_produces_null_outputs_everywhere`
# (every level off) and `remote_dns_disabled_while_five_other_levels_are_on` (this
# level off, the other five ON). The second exists because review measured that
# the first ALONE cannot tell WHICH key the guard reads — a guard rewritten to
# `try(local.bastion.enabled, false)` passed the entire suite.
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
