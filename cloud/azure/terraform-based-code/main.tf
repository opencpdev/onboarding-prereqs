# =============================================================================
# main.tf — root module wiring (E-01, DL-T5). Conditional instantiation via
# `count = enabled ? 1 : 0` (not `for_each`) keeps each module's address
# stable across enable/disable toggles, for clean diffs.
#
# No inputs are wired yet — every module under modules/ is still an empty
# placeholder (Epics F..L build their actual resources/variables/outputs).
# This file only establishes the dispatch mechanism itself; module arguments
# and cross-module references (network -> identity -> aks, etc.) land as
# each module gains real variables.
# =============================================================================

module "network" {
  source = "./modules/network"
  count  = try(local.network.enabled, false) ? 1 : 0

  resource_group_name   = local.config.resourceGroup
  location              = local.config.location
  vnet_name             = local.network.vnet.name
  vnet_address_prefixes = local.network.vnet.addressPrefixes
  subnets = [
    for s in try(local.network.subnets, []) : {
      name           = s.name
      address_prefix = s.addressPrefix
      delegation     = try(s.delegation, null)
    }
  ]
}

module "identity" {
  source = "./modules/identity"
  count  = try(local.identity.enabled, false) ? 1 : 0

  resource_group_name     = local.config.resourceGroup
  location                = local.config.location
  control_plane_uami_name = local.identity.controlPlaneUami
  kubelet_uami_name       = local.identity.kubeletUami
}

module "egress" {
  source = "./modules/egress"
  count  = try(local.egress.enabled, false) ? 1 : 0
}

module "aks" {
  source = "./modules/aks"
  count  = try(local.aks.enabled, false) ? 1 : 0
}

module "bastion" {
  source = "./modules/bastion"
  count  = try(local.bastion.enabled, false) ? 1 : 0
}

module "access" {
  source = "./modules/access"
  count  = try(local.access.enabled, false) ? 1 : 0
}

module "remote_dns" {
  source = "./modules/remote_dns"
  count  = try(local.dns_resolver.enabled, false) ? 1 : 0
}
