# =============================================================================
# naming.tf — prefix validation + reserved-name guard (DL-1, D-01).
#
# input.yaml's names are AUTHORITATIVE. This does NOT prepend a prefix — that
# would double-prefix an already-correct name (e.g.
# opencp-dev-opencp-dev-vnet). It only VALIDATES that every non-reserved
# resource name already carries `config.prefix`, and lets the two
# Azure-reserved subnet names pass through unchecked (they must be spelled
# exactly, never prefixed — already separately enforced in validation.tf's
# B-05 checks).
# =============================================================================

locals {
  naming_prefix   = try(local.config.prefix, "")
  naming_reserved = ["AzureFirewallSubnet", "AzureBastionSubnet"]

  # Every resource-name field DL-1's prefix rule applies to, gathered across
  # the schema. Subnet names are handled separately below since some of them
  # are legitimately reserved. Deliberately excluded: backend.azurerm.*
  # (Azure storage account names can't even contain hyphens, so the dashed
  # prefix doesn't apply there — that's Epic C's concern, not this one's).
  naming_checked_names = compact([
    try(local.network.vnet.name, null),
    try(local.identity.controlPlaneUami, null),
    try(local.identity.kubeletUami, null),
    try(local.egress.firewallName, null),
    try(local.egress.firewallPublicIp, null),
    try(local.egress.routeTable, null),
    try(local.aks.name, null),
    try(local.aks.dnsPrefix, null),
    try(local.bastion.name, null),
    try(local.bastion.publicIp, null),
    try(local.dns_resolver.name, null),
    try(local.dns_resolver.inboundEndpointName, null),
    try(local.config.resourceGroup, null),
  ])

  naming_unprefixed_names = [
    for n in local.naming_checked_names : n
    if local.naming_prefix != "" && !startswith(n, "${local.naming_prefix}-")
  ]

  # Subnets: a name must EITHER be a reserved Azure name (pass through
  # verbatim) OR carry the prefix.
  # READS THE AUTHORED LIST ON PURPOSE (O-01 round-1 finding 1 swept every raw
  # read; this one is kept). A badly-named subnet is badly named whether or not
  # an item-scope `lifecycle.create: false` currently switches it off, and
  # reading `local.items_kept` here would let that key SILENCE a naming
  # violation. Stricter than the resolved set, never looser.
  # R-53(a) NULL-SAFE, AND THE NORMALISATION IS A SEPARATE PASS ON PURPOSE:
  # `contains()` and `startswith()` both throw on a null, and folding a blank
  # check into the same `if` would rely on HCL short-circuiting an argument it
  # has already evaluated. Normalising first and filtering second does not.
  # A blank name is rejected by the item-identity precondition in
  # validation.tf; this only has to let that message be the one heard.
  naming_unprefixed_subnets = [
    for n in [for s in try(local.network.subnets, []) : try(coalesce(s.name, ""), "")] : n
    if n != "" && !contains(local.naming_reserved, n) && local.naming_prefix != "" && !startswith(n, "${local.naming_prefix}-")
  ]
}

resource "terraform_data" "naming" {
  input = "opencp-iac-tf naming validation"

  lifecycle {
    precondition {
      condition     = length(local.naming_unprefixed_names) == 0
      error_message = "The following resource name(s) must carry the \"${local.naming_prefix}-\" prefix (DL-1): ${join(", ", local.naming_unprefixed_names)}."
    }

    precondition {
      condition     = length(local.naming_unprefixed_subnets) == 0
      error_message = "The following network.subnets[] name(s) must carry the \"${local.naming_prefix}-\" prefix, unless reserved (AzureFirewallSubnet/AzureBastionSubnet) (DL-1): ${join(", ", local.naming_unprefixed_subnets)}."
    }
  }
}
