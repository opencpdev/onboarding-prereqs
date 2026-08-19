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
