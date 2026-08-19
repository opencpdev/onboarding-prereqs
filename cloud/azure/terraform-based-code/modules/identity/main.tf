# =============================================================================
# modules/identity/main.tf — identity level (PRD §8.2). G-01/G-02: both
# UAMIs. The Network Contributor role assignment (G-03) lands next.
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

# G-03, DL-4: Network Contributor on the VNet, effective BEFORE cluster
# create (R-5) — the control-plane UAMI plugs worker machines into the
# network during AKS creation. No explicit `name` (Terraform auto-generates
# the assignment GUID for idempotency). The explicit depends_on is
# belt-and-suspenders on top of the implicit principal_id reference; Epic I
# (aks module) will add its own depends_on from the cluster to this
# assignment for the same real-world eventual-consistency reason.
resource "azurerm_role_assignment" "network_contributor" {
  scope                = var.vnet_id
  role_definition_name = "Network Contributor"
  principal_id          = azurerm_user_assigned_identity.control_plane.principal_id

  depends_on = [azurerm_user_assigned_identity.control_plane]
}
