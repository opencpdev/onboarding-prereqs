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

# ---- L-03: the inbound endpoint --------------------------------------------
#
# NOTE for future edits: neither variable below has a `default`, and that is
# load-bearing. Drop-detection for BOTH root passthroughs rests on it — deleting
# either line from main.tf is caught by `terraform validate` ("Missing required
# argument"), not by any test. Adding a default here would silently remove that
# protection.

variable "inbound_endpoint_name" {
  description = "Inbound endpoint name (from dnsResolver.inboundEndpointName)."
  type        = string
}

variable "inbound_subnet_id" {
  description = "Id of the RESERVED `...-resolver-inbound` subnet the endpoint's ip_configurations block sits in (DL-9, from dnsResolver.inboundSubnet resolved against the network level's subnet map). PRD §8.7 builds only the inbound ENDPOINT. Note the subnet situation is a DEVIATION from PRD.md:163/212, which say the `...-resolver-outbound` subnet is not provisioned: this repo's `input.example.yaml` and fixtures declare it under `network.subnets`, so it IS created — which is why passing its id here would be legal Terraform and the wrong intent."
  type        = string
}
