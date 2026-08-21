# =============================================================================
# modules/identity/main.tf — identity level (PRD §8.2). G-01/G-02: both
# UAMIs. G-03/R-01: role assignments driven by identity.roleAssignments[].
# =============================================================================

resource "azurerm_user_assigned_identity" "control_plane" {
  name                = var.control_plane_uami_name
  resource_group_name = var.resource_group_name
  location            = var.location
}

resource "azurerm_user_assigned_identity" "kubelet" {
  name                = var.kubelet_uami_name
  resource_group_name = var.resource_group_name
  location            = var.location
}

# R-01 (Epic-A-I-fixes, fixes G-03): the original implementation hardcoded a
# single Network Contributor/controlPlaneUami/vnet assignment and never read
# identity.roleAssignments[] at all, and never set principal_type or
# skip_service_principal_aad_check. Now driven for real by var.role_assignments
# (PRD §8.2): "assignee" resolves to whichever UAMI's principal_id via
# local.uami_principal_ids; "scope" only defines the "vnet" keyword today
# (mapped to var.vnet_id) and passes anything else through as a literal id.
# No explicit `name` (Terraform auto-generates the assignment GUID for
# idempotency).
#
# principal_type = "ServicePrincipal" + skip_service_principal_aad_check =
# true (R-5): assigning a role to a UAMI's principal_id in the same apply
# that creates the UAMI is the canonical scenario where AAD hasn't finished
# replicating the new principal yet — azurerm's default AAD existence check
# would intermittently fail here even though the principal is real.
# depends_on is belt-and-suspenders on top of the implicit principal_id
# reference; Epic I (aks module) will add its own depends_on from the cluster
# to these assignments for the same real-world eventual-consistency reason.
locals {
  uami_principal_ids = {
    controlPlaneUami = azurerm_user_assigned_identity.control_plane.principal_id
    kubeletUami      = azurerm_user_assigned_identity.kubelet.principal_id
  }
}

resource "azurerm_role_assignment" "this" {
  for_each = { for idx, ra in var.role_assignments : tostring(idx) => ra }

  scope                            = each.value.scope == "vnet" ? var.vnet_id : each.value.scope
  role_definition_name             = each.value.role
  principal_id                     = local.uami_principal_ids[each.value.assignee]
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true

  depends_on = [azurerm_user_assigned_identity.control_plane, azurerm_user_assigned_identity.kubelet]
}
