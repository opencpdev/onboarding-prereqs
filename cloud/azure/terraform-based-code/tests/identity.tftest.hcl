# =============================================================================
# tests/identity.tftest.hcl — native mock_provider test for modules/identity
# (G-05, PRD §14 T1, DL-15). No real Azure credentials needed.
# =============================================================================

mock_provider "azurerm" {}

run "control_plane_uami_has_correct_name_rg_location" {
  # G-01: written BEFORE the resource/variables exist — expected red first.
  command = plan

  module {
    source = "./modules/identity"
  }

  variables {
    resource_group_name     = "opencp-dev-control-plane-opencp"
    location                 = "westus2"
    control_plane_uami_name  = "opencp-dev-aks-cp-uami"
    kubelet_uami_name        = "opencp-dev-aks-kubelet-uami"
    vnet_id                  = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet"
  }

  assert {
    condition     = azurerm_user_assigned_identity.control_plane.name == "opencp-dev-aks-cp-uami"
    error_message = "control-plane UAMI name must equal var.control_plane_uami_name"
  }

  assert {
    condition     = azurerm_user_assigned_identity.control_plane.resource_group_name == "opencp-dev-control-plane-opencp"
    error_message = "control-plane UAMI must be in the configured resource group"
  }

  assert {
    condition     = azurerm_user_assigned_identity.control_plane.location == "westus2"
    error_message = "control-plane UAMI must be in the configured location"
  }
}

run "kubelet_uami_has_correct_name_rg_location" {
  # G-02: written BEFORE the kubelet UAMI resource/variable exist —
  # expected red first.
  command = plan

  module {
    source = "./modules/identity"
  }

  variables {
    resource_group_name     = "opencp-dev-control-plane-opencp"
    location                 = "westus2"
    control_plane_uami_name  = "opencp-dev-aks-cp-uami"
    kubelet_uami_name        = "opencp-dev-aks-kubelet-uami"
    vnet_id                  = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet"
  }

  assert {
    condition     = azurerm_user_assigned_identity.kubelet.name == "opencp-dev-aks-kubelet-uami"
    error_message = "kubelet UAMI name must equal var.kubelet_uami_name"
  }

  assert {
    condition     = azurerm_user_assigned_identity.kubelet.resource_group_name == "opencp-dev-control-plane-opencp"
    error_message = "kubelet UAMI must be in the configured resource group"
  }

  assert {
    condition     = azurerm_user_assigned_identity.kubelet.location == "westus2"
    error_message = "kubelet UAMI must be in the configured location"
  }
}

run "network_contributor_role_assignment_on_vnet" {
  # G-03, DL-4: written BEFORE the role assignment resource/variable exist —
  # expected red first. Uses apply (fully mocked) since principal_id is a
  # computed attribute, unknown at plan time even under mock_provider
  # (learned this in F-04).
  command = apply

  module {
    source = "./modules/identity"
  }

  variables {
    resource_group_name     = "opencp-dev-control-plane-opencp"
    location                 = "westus2"
    control_plane_uami_name  = "opencp-dev-aks-cp-uami"
    kubelet_uami_name        = "opencp-dev-aks-kubelet-uami"
    vnet_id                  = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet"
  }

  assert {
    condition     = azurerm_role_assignment.network_contributor.scope == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet"
    error_message = "role assignment scope must equal var.vnet_id (DL-4)"
  }

  assert {
    condition     = azurerm_role_assignment.network_contributor.role_definition_name == "Network Contributor"
    error_message = "role assignment must grant Network Contributor"
  }

  assert {
    condition     = azurerm_role_assignment.network_contributor.principal_id == azurerm_user_assigned_identity.control_plane.principal_id
    error_message = "role assignment principal must be the control-plane UAMI"
  }
}

run "outputs_expose_real_uami_ids_principal_ids_client_ids" {
  # G-04, PRD §8.2 exports: written BEFORE outputs.tf has id/client_id (only
  # principal_id is real today) — expected red first. Uses apply since these
  # are all computed attributes (learned in F-04/G-03).
  command = apply

  module {
    source = "./modules/identity"
  }

  variables {
    resource_group_name     = "opencp-dev-control-plane-opencp"
    location                 = "westus2"
    control_plane_uami_name  = "opencp-dev-aks-cp-uami"
    kubelet_uami_name        = "opencp-dev-aks-kubelet-uami"
    vnet_id                  = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet"
  }

  assert {
    condition     = output.cp_uami_id == azurerm_user_assigned_identity.control_plane.id
    error_message = "cp_uami_id must reference the real control-plane UAMI resource id"
  }

  assert {
    condition     = output.cp_uami_principal_id == azurerm_user_assigned_identity.control_plane.principal_id
    error_message = "cp_uami_principal_id must reference the real control-plane UAMI principal id"
  }

  assert {
    condition     = output.cp_uami_client_id == azurerm_user_assigned_identity.control_plane.client_id
    error_message = "cp_uami_client_id must reference the real control-plane UAMI client id"
  }

  assert {
    condition     = output.kubelet_uami_id == azurerm_user_assigned_identity.kubelet.id
    error_message = "kubelet_uami_id must reference the real kubelet UAMI resource id"
  }

  assert {
    condition     = output.kubelet_uami_principal_id == azurerm_user_assigned_identity.kubelet.principal_id
    error_message = "kubelet_uami_principal_id must reference the real kubelet UAMI principal id"
  }

  assert {
    condition     = output.kubelet_uami_client_id == azurerm_user_assigned_identity.kubelet.client_id
    error_message = "kubelet_uami_client_id must reference the real kubelet UAMI client id"
  }
}
