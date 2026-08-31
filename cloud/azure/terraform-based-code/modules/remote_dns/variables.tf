# =============================================================================
# modules/remote_dns/variables.tf — module inputs (Epic L, PRD §8.7).
#
# No `enabled` variable and no internal count: the guard is `count` on the
# module CALL in root main.tf (L-01), the same decision as H-01/egress,
# J-01/bastion and K-01/access. "disabled => no resources" is therefore a ROOT
# property, asserted in tests/root_dispatch.tftest.hcl.
# =============================================================================

variable "resource_group_name" {
  description = "Resource group for the private DNS resolver (from config.resourceGroup)."
  type        = string
}

variable "location" {
  description = "Azure region (from config.location)."
  type        = string
}

# ---- L-02: the resolver itself ---------------------------------------------

variable "resolver_name" {
  description = "Private DNS resolver name (from dnsResolver.name)."
  type        = string
}

variable "vnet_id" {
  description = "Id of the VNet this resolver is linked to (from the network level's vnet_id). PRD §8.7 \"linked to the vnet\"; azurerm 4.81.0 expresses this as the required `virtual_network_id` attribute, verified by schema probe (R-3) — not a nested block, so no azapi fallback is needed."
  type        = string
}
