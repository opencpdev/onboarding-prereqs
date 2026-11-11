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
  # CONTENT-KEYED, NOT INDEX-KEYED (O-01/R-39). This read
  # `{ for idx, ra in var.role_assignments : tostring(idx) => ra }`, which keys
  # each assignment by its POSITION in `input.yaml`. Two consequences, the
  # second of which blocked per-item lifecycle outright:
  #   - reordering the list renumbers every key, so Terraform destroys and
  #     recreates live role assignments nobody edited;
  #   - removing one entry -- which is exactly what `lifecycle.create: false`
  #     now does -- shifts every later entry down one key, so skipping one
  #     assignment would have destroyed and recreated the survivors.
  # `modules/access` was deliberately content-keyed at K-02 for the first
  # reason ("reordering input.yaml cannot destroy/recreate live cluster-admin
  # bindings"); this module carried no rationale for differing. The key format
  # matches `local._lifecycle_item_lists` in lifecycle.tf so the root and the
  # module agree on an item's identity.
  # MIGRATION COST IS ZERO RIGHT NOW and that is why it is done here: nothing
  # has ever been applied to a real subscription -- every MV row is still open
  # -- so there is no state holding the old keys.
  for_each = { for ra in var.role_assignments : "${ra.role}|${ra.assignee}|${ra.scope}" => ra }

  scope                            = each.value.scope == "vnet" ? var.vnet_id : each.value.scope
  role_definition_name             = each.value.role
  principal_id                     = local.uami_principal_ids[each.value.assignee]
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true

  depends_on = [azurerm_user_assigned_identity.control_plane, azurerm_user_assigned_identity.kubelet]
}
