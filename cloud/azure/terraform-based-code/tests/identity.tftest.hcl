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
    location                = "westus2"
    control_plane_uami_name = "opencp-dev-aks-cp-uami"
    kubelet_uami_name       = "opencp-dev-aks-kubelet-uami"
    vnet_id                 = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet"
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
    location                = "westus2"
    control_plane_uami_name = "opencp-dev-aks-cp-uami"
    kubelet_uami_name       = "opencp-dev-aks-kubelet-uami"
    vnet_id                 = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet"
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
  #
  # R-01 (Epic-A-I-fixes, fixes G-03): the original implementation hardcoded
  # this single assignment and never read identity.roleAssignments[] at all,
  # and never set principal_type/skip_service_principal_aad_check. Updated to
  # drive the assignment from var.role_assignments and assert the two new
  # attributes.
  #
  # KEYED BY CONTENT (O-01/R-39), so the address is
  # azurerm_role_assignment.this["<role>|<assignee>|<scope>"]. This said "keyed
  # by list index" and was true until per-item lifecycle needed to REMOVE
  # entries: an index key renumbers every survivor on a removal, so skipping
  # one assignment would destroy and recreate the others. modules/access was
  # content-keyed at K-02 for the same hazard; this module carried no
  # rationale for differing.
  command = apply

  module {
    source = "./modules/identity"
  }

  variables {
    resource_group_name     = "opencp-dev-control-plane-opencp"
    location                = "westus2"
    control_plane_uami_name = "opencp-dev-aks-cp-uami"
    kubelet_uami_name       = "opencp-dev-aks-kubelet-uami"
    vnet_id                 = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet"
    role_assignments = [
      { role = "Network Contributor", assignee = "controlPlaneUami", scope = "vnet" }
    ]
  }

  assert {
    # O-01/R-39: CONTENT KEY, not the index `"0"` this asserted until the
    # module was re-keyed. Index keys renumber the survivors whenever an entry
    # is removed -- which is exactly what an item-scope `lifecycle.create:
    # false` does -- so filtering was not safely possible on them. The address
    # changing is the POINT of that fix, not a casualty of it.
    condition     = azurerm_role_assignment.this["Network Contributor|controlPlaneUami|vnet"].scope == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet"
    error_message = "role assignment scope must equal var.vnet_id when scope keyword is 'vnet' (DL-4)"
  }

  assert {
    condition     = azurerm_role_assignment.this["Network Contributor|controlPlaneUami|vnet"].role_definition_name == "Network Contributor"
    error_message = "role assignment must grant the role named in var.role_assignments"
  }

  assert {
    condition     = azurerm_role_assignment.this["Network Contributor|controlPlaneUami|vnet"].principal_id == azurerm_user_assigned_identity.control_plane.principal_id
    error_message = "role assignment principal must resolve 'controlPlaneUami' to the control-plane UAMI"
  }

  assert {
    condition     = azurerm_role_assignment.this["Network Contributor|controlPlaneUami|vnet"].principal_type == "ServicePrincipal"
    error_message = "role assignment must set principal_type=ServicePrincipal (PRD §8.2)"
  }

  assert {
    condition     = azurerm_role_assignment.this["Network Contributor|controlPlaneUami|vnet"].skip_service_principal_aad_check == true
    error_message = "role assignment must set skip_service_principal_aad_check=true (R-5: UAMI principal_id assigned in the same apply that creates it hits AAD replication lag otherwise)"
  }
}

run "role_assignments_reads_full_list_not_hardcoded" {
  # R-01 (Epic-A-I-fixes, fixes G-03): this is the regression test for the
  # actual bug the retrospective audit found — the previous implementation
  # created exactly one hardcoded Network Contributor/controlPlaneUami
  # assignment no matter what identity.roleAssignments[] contained. A single-
  # entry test (above) can't distinguish "reads the list" from "hardcoded to
  # match the one entry everyone happens to configure" — this run supplies a
  # SECOND entry with a different role and a different assignee
  # (kubeletUami) to prove the resource is genuinely driven by the list.
  command = apply

  module {
    source = "./modules/identity"
  }

  variables {
    resource_group_name     = "opencp-dev-control-plane-opencp"
    location                = "westus2"
    control_plane_uami_name = "opencp-dev-aks-cp-uami"
    kubelet_uami_name       = "opencp-dev-aks-kubelet-uami"
    vnet_id                 = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet"
    role_assignments = [
      { role = "Network Contributor", assignee = "controlPlaneUami", scope = "vnet" },
      { role = "Reader", assignee = "kubeletUami", scope = "vnet" }
    ]
  }

  assert {
    condition     = length(azurerm_role_assignment.this) == 2
    error_message = "exactly 2 role assignments must be created, one per var.role_assignments entry"
  }

  assert {
    condition     = azurerm_role_assignment.this["Network Contributor|controlPlaneUami|vnet"].role_definition_name == "Network Contributor" && azurerm_role_assignment.this["Network Contributor|controlPlaneUami|vnet"].principal_id == azurerm_user_assigned_identity.control_plane.principal_id
    error_message = "first entry must grant Network Contributor to the control-plane UAMI"
  }

  assert {
    condition     = azurerm_role_assignment.this["Reader|kubeletUami|vnet"].role_definition_name == "Reader" && azurerm_role_assignment.this["Reader|kubeletUami|vnet"].principal_id == azurerm_user_assigned_identity.kubelet.principal_id
    error_message = "second entry must grant Reader to the kubelet UAMI — proves assignee resolution isn't hardcoded to controlPlaneUami"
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
    location                = "westus2"
    control_plane_uami_name = "opencp-dev-aks-cp-uami"
    kubelet_uami_name       = "opencp-dev-aks-kubelet-uami"
    vnet_id                 = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet"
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
