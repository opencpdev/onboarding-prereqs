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
