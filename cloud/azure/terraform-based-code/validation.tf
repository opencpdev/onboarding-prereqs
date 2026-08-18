# =============================================================================
# validation.tf — precondition gates (HARD-fail the plan), PRD §9 / DL-T3.
#
# B-03 scope ONLY: presence of required keys per *enabled* level, via can()
# (true iff the key exists at all, regardless of value — so e.g.
# aks.apiServerSubnet = "" still counts as present, per the schema). Every
# other validation rule (CIDR/overlap = B-04, reserved names = B-05,
# cross-refs/cross-level enablement = B-06, lifecycle conflict = Epic O, and
# advisory `check {}` blocks = B-07) is added as its own `precondition` in
# this same resource later, so one `terraform plan` surfaces every violation.
# =============================================================================
resource "terraform_data" "validation" {
  input = "opencp-iac-tf input.yaml validation"

  lifecycle {
    # ---- config.* (global; always required) --------------------------------
    precondition {
      condition = (
        can(local.config.prefix) &&
        can(local.config.location) &&
        can(local.config.subscriptionId) &&
        can(local.config.resourceGroup) &&
        can(local.config.sshPublicKeyPath)
      )
      error_message = "config.{prefix,location,subscriptionId,resourceGroup,sshPublicKeyPath} are all required (PRD §9)."
    }

    # ---- network -------------------------------------------------------------
    precondition {
      condition = !try(local.network.enabled, false) || (
        can(local.network.vnet.name) &&
        length(try(local.network.vnet.addressPrefixes, [])) > 0 &&
        length(try(local.network.subnets, [])) > 0
      )
      error_message = "network.enabled requires network.vnet.name, a non-empty network.vnet.addressPrefixes, and a non-empty network.subnets."
    }

    # ---- identity -------------------------------------------------------------
    precondition {
      condition = !try(local.identity.enabled, false) || (
        can(local.identity.controlPlaneUami) &&
        can(local.identity.kubeletUami) &&
        length(try(local.identity.roleAssignments, [])) > 0
      )
      error_message = "identity.enabled requires controlPlaneUami, kubeletUami, and a non-empty roleAssignments list."
    }

    # ---- egress (optional) -----------------------------------------------------
    precondition {
      condition = !try(local.egress.enabled, false) || (
        can(local.egress.firewallName) &&
        can(local.egress.firewallPublicIp) &&
        can(local.egress.routeTable) &&
        length(try(local.egress.associateSubnets, [])) > 0
      )
      error_message = "egress.enabled requires firewallName, firewallPublicIp, routeTable, and a non-empty associateSubnets list."
    }

    # ---- aks --------------------------------------------------------------------
    precondition {
      condition = !try(local.aks.enabled, false) || (
        can(local.aks.name) &&
        can(local.aks.dnsPrefix) &&
        can(local.aks.kubernetesVersion) &&
        can(local.aks.nodeSubnet) &&
        can(local.aks.apiServerSubnet) &&
        can(local.aks.podCidr) &&
        can(local.aks.serviceCidr) &&
        can(local.aks.dnsServiceIp) &&
        can(local.aks.nodeVmSize)
      )
      error_message = "aks.enabled requires name, dnsPrefix, kubernetesVersion, nodeSubnet, apiServerSubnet (\"\" allowed), podCidr, serviceCidr, dnsServiceIp, and nodeVmSize."
    }

    # ---- bastion ------------------------------------------------------------------
    precondition {
      condition = !try(local.bastion.enabled, false) || (
        can(local.bastion.name) &&
        can(local.bastion.publicIp) &&
        can(local.bastion.sku)
      )
      error_message = "bastion.enabled requires name, publicIp, and sku."
    }

    # ---- access -------------------------------------------------------------------
    precondition {
      condition = !try(local.access.enabled, false) || length(try(local.access.aksRbacRoleAssignments, [])) > 0
      error_message = "access.enabled requires a non-empty aksRbacRoleAssignments list."
    }

    # ---- dnsResolver (optional) ------------------------------------------------------
    precondition {
      condition = !try(local.dns_resolver.enabled, false) || (
        can(local.dns_resolver.name) &&
        can(local.dns_resolver.inboundEndpointName) &&
        can(local.dns_resolver.inboundSubnet)
      )
      error_message = "dnsResolver.enabled requires name, inboundEndpointName, and inboundSubnet."
    }
  }
}
