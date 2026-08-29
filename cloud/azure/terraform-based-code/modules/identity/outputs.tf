# =============================================================================
# modules/identity/outputs.tf — all real as of G-04 (PRD §8.2 exports:
# {id, principalId, clientId} for both UAMIs).
# =============================================================================
output "cp_uami_id" {
  value = azurerm_user_assigned_identity.control_plane.id
}

output "cp_uami_principal_id" {
  value = azurerm_user_assigned_identity.control_plane.principal_id
}

output "cp_uami_client_id" {
  value = azurerm_user_assigned_identity.control_plane.client_id
}

output "kubelet_uami_id" {
  value = azurerm_user_assigned_identity.kubelet.id
}

output "kubelet_uami_principal_id" {
  value = azurerm_user_assigned_identity.kubelet.principal_id
}

output "kubelet_uami_client_id" {
  value = azurerm_user_assigned_identity.kubelet.client_id
}

# R-29 (Epic-A-I-fixes): root->module passthrough wiring proof. A `terraform
# test` assert can only read a module's DECLARED outputs, never its internal
# resource attributes, when the module is exercised through root main.tf (the
# R-10 finding). This module's own tests hand-supply these values, so they
# prove the RESOURCE but can never prove the WIRING in main.tf. A 57-arg
# mutation sweep found a wrong value here was silently accepted. These echo
# the config-derived values back OFF THE REAL RESOURCES (not off var.*), so a
# root-level test can assert main.tf wired them correctly.
output "wiring" {
  value = {
    resource_group_name     = azurerm_user_assigned_identity.control_plane.resource_group_name
    location                = azurerm_user_assigned_identity.control_plane.location
    control_plane_uami_name = azurerm_user_assigned_identity.control_plane.name
    kubelet_uami_name       = azurerm_user_assigned_identity.kubelet.name
    role_assignment_scopes  = { for k, ra in azurerm_role_assignment.this : k => ra.scope }
    role_assignment_roles   = { for k, ra in azurerm_role_assignment.this : k => ra.role_definition_name }
    # R-29 round 2 (review finding 1): `assignee` had NO coverage — flipping it
    # to "kubeletUami" left the whole suite green while granting Network
    # Contributor on the VNet to the KUBELET UAMI instead of the control-plane
    # one. Same DL-4/R-5 guarantee as the cp<->kubelet id swap, and the more
    # dangerous half: the cluster comes up with no VNet permission for its
    # control-plane identity.
    role_assignment_principal_ids = { for k, ra in azurerm_role_assignment.this : k => ra.principal_id }
  }
}
