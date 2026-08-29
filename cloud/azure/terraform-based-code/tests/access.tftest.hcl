# =============================================================================
# tests/access.tftest.hcl — native mock_provider test for modules/access
# (Epic K, PRD §14 T1). No real Azure credentials needed.
#
# K-01 (`count` guard) is proven at the ROOT, not here: the guard lives on the
# module CALL (`count = try(local.access.enabled, false) ? 1 : 0`, main.tf) —
# the module has no internal count guard, the same decision modules/egress
# records for H-01 and modules/bastion for J-01. Root-level coverage is in
# tests/root_dispatch.tftest.hcl (disabled => access outputs null; enabled =>
# real). This file covers the module's own resources, starting with K-02's
# AKS RBAC role assignments.
# =============================================================================

mock_provider "azurerm" {}

run "aks_rbac_role_assignments_scoped_to_cluster_with_group_principal" {
  # K-02: written BEFORE azurerm_role_assignment.aks_rbac exists — expected red
  # first. PRD §8.6: one assignment per access.aksRbacRoleAssignments[], with
  # principal_id = the Entra GROUP object id, principal_type = "Group",
  # role_definition_name = the configured role, and scope = the CLUSTER id.
  #
  # principal_type = "Group" is a genuine fixed decision, not a passthrough:
  # inputs/schema.cue's #AksRbacRoleAssignment declares only `role` and
  # `groupObjectId`, so there is no config field for it and no other valid
  # value — these assignments are group-based by construction (the I-03 test).
  # Contrast modules/identity, which sets "ServicePrincipal" for UAMIs and
  # additionally needs skip_service_principal_aad_check; that flag is for
  # service principals only and is deliberately NOT set here.
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    cluster_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ContainerService/managedClusters/opencp-dev-aks"
    aks_rbac_role_assignments = [
      {
        role            = "Azure Kubernetes Service RBAC Cluster Admin"
        group_object_id = "11111111-1111-1111-1111-111111111111"
      },
    ]
  }

  assert {
    condition     = length(azurerm_role_assignment.aks_rbac) == 1
    error_message = "one azurerm_role_assignment must be created per access.aksRbacRoleAssignments[] entry"
  }

  assert {
    condition     = azurerm_role_assignment.aks_rbac["Azure Kubernetes Service RBAC Cluster Admin|11111111-1111-1111-1111-111111111111"].scope == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ContainerService/managedClusters/opencp-dev-aks"
    error_message = "scope must be the AKS CLUSTER id (PRD §8.6), not the resource group or subscription"
  }

  assert {
    condition     = azurerm_role_assignment.aks_rbac["Azure Kubernetes Service RBAC Cluster Admin|11111111-1111-1111-1111-111111111111"].role_definition_name == "Azure Kubernetes Service RBAC Cluster Admin"
    error_message = "role_definition_name must equal the configured role"
  }

  assert {
    condition     = azurerm_role_assignment.aks_rbac["Azure Kubernetes Service RBAC Cluster Admin|11111111-1111-1111-1111-111111111111"].principal_id == "11111111-1111-1111-1111-111111111111"
    error_message = "principal_id must equal the configured groupObjectId"
  }

  assert {
    condition     = azurerm_role_assignment.aks_rbac["Azure Kubernetes Service RBAC Cluster Admin|11111111-1111-1111-1111-111111111111"].principal_type == "Group"
    error_message = "principal_type must be \"Group\" — these are Entra group assignments, not service principals (PRD §8.6)"
  }
}

run "multiple_role_assignments_each_get_their_own_values" {
  # K-02, R-01 lesson: a single-entry list cannot distinguish "iterates the
  # configured list" from "emits one hardcoded assignment". Two entries with
  # deliberately DIFFERENT roles and group ids prove the for_each is real and
  # that values are not swapped between entries.
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    cluster_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-k02-rg/providers/Microsoft.ContainerService/managedClusters/opencp-k02-aks"
    aks_rbac_role_assignments = [
      {
        role            = "Azure Kubernetes Service RBAC Cluster Admin"
        group_object_id = "22222222-2222-2222-2222-222222222222"
      },
      {
        role            = "Azure Kubernetes Service RBAC Reader"
        group_object_id = "33333333-3333-3333-3333-333333333333"
      },
    ]
  }

  assert {
    condition     = length(azurerm_role_assignment.aks_rbac) == 2
    error_message = "two configured assignments must produce two resources"
  }

  assert {
    condition     = azurerm_role_assignment.aks_rbac["Azure Kubernetes Service RBAC Cluster Admin|22222222-2222-2222-2222-222222222222"].role_definition_name == "Azure Kubernetes Service RBAC Cluster Admin" && azurerm_role_assignment.aks_rbac["Azure Kubernetes Service RBAC Cluster Admin|22222222-2222-2222-2222-222222222222"].principal_id == "22222222-2222-2222-2222-222222222222"
    error_message = "entry 0 must carry ITS OWN role and group id, not another entry's or a hardcoded pair"
  }

  assert {
    condition     = azurerm_role_assignment.aks_rbac["Azure Kubernetes Service RBAC Reader|33333333-3333-3333-3333-333333333333"].role_definition_name == "Azure Kubernetes Service RBAC Reader" && azurerm_role_assignment.aks_rbac["Azure Kubernetes Service RBAC Reader|33333333-3333-3333-3333-333333333333"].principal_id == "33333333-3333-3333-3333-333333333333"
    error_message = "entry 1 must carry ITS OWN role and group id — proves the for_each is not hardcoded to the first entry"
  }

  assert {
    condition     = azurerm_role_assignment.aks_rbac["Azure Kubernetes Service RBAC Reader|33333333-3333-3333-3333-333333333333"].scope == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-k02-rg/providers/Microsoft.ContainerService/managedClusters/opencp-k02-aks"
    error_message = "scope must reflect a non-default var.cluster_id, not a hardcoded cluster id"
  }
}

run "empty_role_assignment_list_creates_no_assignments" {
  # K-02, contract corrected per adversarial review (finding 3): at the ROOT an
  # empty list is NOT legal — validation.tf hard-fails `access.enabled` with an
  # empty aksRbacRoleAssignments (negative fixture bad-access-empty-rbac.yaml,
  # run bad_access_empty_rbac_fails, added under R-22). So this run does NOT
  # describe the config contract; it pins a MODULE-REUSE property: the module
  # itself tolerates an empty list and emits zero resources rather than
  # erroring, which keeps it composable outside this root. Distinct from K-01's
  # count guard, which switches the whole module off.
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    cluster_id                = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ContainerService/managedClusters/opencp-dev-aks"
    aks_rbac_role_assignments = []
  }

  assert {
    condition     = length(azurerm_role_assignment.aks_rbac) == 0
    error_message = "an empty aksRbacRoleAssignments list must create no role assignments, not error"
  }
}

run "wiring_output_faithfully_echoes_the_real_resources" {
  # K-02, adversarial-review finding 2: the R-29 `wiring` output is the thing
  # root-level assertions read, so if IT lies, those assertions prove nothing.
  # Proven live at the time: hardcoding `assignment_count = 1`, or emitting a
  # literal "Group" for principal_types, or echoing `var.cluster_id` instead of
  # `ra.scope`, all left the full suite green — the root assertions could not
  # tell the difference. This run compares every wiring field against the REAL
  # resource attributes, so the indirection is no longer load-bearing on trust.
  #
  # HONEST LIMIT (measured across two review rounds; the first statement of it
  # here was itself incomplete and is corrected below).
  #
  # **No wiring field can be proven to come from the RESOURCE rather than from
  # an equal config-derived expression.** That is inherent to a plan-time mock
  # harness, not a weakness of these assertions: the reviewer tried to break it
  # with `command = apply` + `override_resource` forcing the real attribute away
  # from the config value, and Terraform kept the config-derived value in both
  # cases (`scope` is Required non-computed; `principal_type` is
  # Optional+Computed but config still wins). So these are genuine EQUIVALENT
  # MUTANTS — unkillable by construction.
  #
  # What IS proven: `assignment_count`, `roles` and `principal_ids` are not
  # CONSTANTS (mutating them to literals is caught). What is NOT provable:
  # `scopes` and `principal_types` cannot even be shown non-constant, because
  # the real value genuinely IS a constant (`var.cluster_id` / "Group"); and
  # `roles`/`principal_ids` can equally be sourced from `split("|", k)` on the
  # content key rather than from the resource, undetectably.
  #
  # Causality worth recording: the F5 content-key change (`"${role}|${group}"`)
  # is what widened this residual from 2 fields to 4 — a fix in one dimension
  # enlarged an equivalent-mutant class in another. Safety still wins (a
  # positional key risks destroying live cluster-admin assignments on reorder),
  # but the trade is real and should be visible, not discovered a third time.
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    cluster_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-k02-wiring-rg/providers/Microsoft.ContainerService/managedClusters/opencp-k02-wiring-aks"
    aks_rbac_role_assignments = [
      {
        role            = "Azure Kubernetes Service RBAC Admin"
        group_object_id = "55555555-5555-5555-5555-555555555555"
      },
      {
        role            = "Azure Kubernetes Service RBAC Writer"
        group_object_id = "66666666-6666-6666-6666-666666666666"
      },
    ]
  }

  assert {
    condition     = output.wiring.assignment_count == length(azurerm_role_assignment.aks_rbac)
    error_message = "wiring.assignment_count must be derived from the real resource count, not a literal"
  }

  assert {
    condition     = output.wiring.scopes == { for k, ra in azurerm_role_assignment.aks_rbac : k => ra.scope }
    error_message = "wiring.scopes must echo the real resources' scope attribute — NOTE: cannot discriminate the var.cluster_id substitution (equivalent mutant, see HONEST LIMIT above); kept for symmetry and for regression value if scope ever stops equalling the input"
  }

  assert {
    condition     = output.wiring.roles == { for k, ra in azurerm_role_assignment.aks_rbac : k => ra.role_definition_name }
    error_message = "wiring.roles must echo the real resources' role_definition_name"
  }

  assert {
    condition     = output.wiring.principal_ids == { for k, ra in azurerm_role_assignment.aks_rbac : k => ra.principal_id }
    error_message = "wiring.principal_ids must echo the real resources' principal_id"
  }

  assert {
    condition     = output.wiring.principal_types == { for k, ra in azurerm_role_assignment.aks_rbac : k => ra.principal_type }
    error_message = "wiring.principal_types must echo the real resources' principal_type — NOTE: cannot discriminate a literal \"Group\" (equivalent mutant, see HONEST LIMIT above); kept for symmetry and for regression value if principal_type ever becomes configurable"
  }
}
