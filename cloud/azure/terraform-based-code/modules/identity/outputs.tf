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
