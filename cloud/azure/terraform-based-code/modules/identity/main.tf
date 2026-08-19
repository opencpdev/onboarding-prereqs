# =============================================================================
# modules/identity/main.tf — identity level (PRD §8.2). G-01: control-plane
# UAMI only; kubelet UAMI (G-02) and the Network Contributor role
# assignment (G-03) land next.
# =============================================================================

resource "azurerm_user_assigned_identity" "control_plane" {
  name                = var.control_plane_uami_name
  resource_group_name = var.resource_group_name
  location            = var.location
}
